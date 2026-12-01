import 'package:flutter/services.dart';
import 'package:csv/csv.dart';
import 'package:latlong2/latlong.dart';

/// Ponto geográfico da base piloto.
/// Somente pontos com coordenadas válidas devem gerar marcadores no mapa.
class PontoOnibus {
  final String id;
  final String nome;
  final double? latitude;
  final double? longitude;
  final String bairro;
  final String tipo;
  final String fonte;
  final String linhasReferenciadas;
  final String status;
  final String observacoes;
  final String precisao;
  final String fonteCoordenada;

  const PontoOnibus({
    required this.id,
    required this.nome,
    required this.latitude,
    required this.longitude,
    required this.bairro,
    required this.tipo,
    required this.fonte,
    required this.linhasReferenciadas,
    required this.status,
    required this.observacoes,
    this.precisao = '',
    this.fonteCoordenada = '',
  });

  bool get possuiCoordenadas => latitude != null && longitude != null;

  /// Converte latitude e longitude em uma coordenada usada pelo flutter_map.
  /// Retorna null quando o ponto não possui coordenadas completas.
  LatLng? get coordenada {
    if (!possuiCoordenadas) return null;
    return LatLng(latitude!, longitude!);
  }

  List<String> get numerosLinhas => linhasReferenciadas
      .split('|')
      .map((linha) => linha.trim())
      .where((linha) => linha.isNotEmpty)
      .toList();
}

/// Linha de ônibus identificada na base de referência.
class LinhaOnibus {
  final String numero;
  final String descricao;
  final String fonte;
  final String pontoAtendimento;
  final String status;

  const LinhaOnibus({
    required this.numero,
    required this.descricao,
    required this.fonte,
    required this.pontoAtendimento,
    required this.status,
  });
}

/// Plataforma interna de um terminal.
/// Não representa um ponto geográfico e não cria marcador no mapa.
class PlataformaTerminal {
  final String idPlataforma;
  final String idTerminal;
  final String terminal;
  final String corPlataforma;
  final String direcaoReferencia;
  final List<String> linhasReferenciadas;
  final String idMoovit;
  final String urlMoovit;
  final String fonteIdentificacao;
  final String statusValidacao;
  final String observacoes;

  const PlataformaTerminal({
    required this.idPlataforma,
    required this.idTerminal,
    required this.terminal,
    required this.corPlataforma,
    required this.direcaoReferencia,
    required this.linhasReferenciadas,
    this.idMoovit = '',
    this.urlMoovit = '',
    this.fonteIdentificacao = '',
    this.statusValidacao = '',
    this.observacoes = '',
  });

  bool atendeLinha(String numeroLinha) {
    return linhasReferenciadas.any(
          (linha) => linha.toLowerCase() == numeroLinha.trim().toLowerCase(),
    );
  }
}

/// Carrega e interpreta os arquivos CSV usados pelo WazeBus.
class DadosOnibus {
  static const String _pasta = 'assets/dados de transporte/';

  List<PontoOnibus> pontos = [];
  List<LinhaOnibus> linhas = [];
  List<PlataformaTerminal> plataformas = [];
  Map<String, ItinerarioLinha> itinerarios = {};


  Future<List<Map<String, String>>> _lerCsv(String nomeArquivo) async {
    final caminho = '$_pasta$nomeArquivo';

    try {
      var conteudo = await rootBundle.loadString(caminho);
      conteudo = conteudo.replaceFirst('\uFEFF', '');

      final registros = Csv(fieldDelimiter: ';').decode(conteudo);

      if (registros.isEmpty) {
        throw FormatException('O arquivo $nomeArquivo está vazio.');
      }

      final cabecalhos = registros.first
          .map((valor) => valor.toString().trim().toLowerCase())
          .toList();

      final resultado = <Map<String, String>>[];

      for (final registro in registros.skip(1)) {
        if (registro.every((valor) => valor.toString().trim().isEmpty)) {
          continue;
        }

        final mapa = <String, String>{};

        for (var i = 0; i < cabecalhos.length; i++) {
          mapa[cabecalhos[i]] = i < registro.length
              ? registro[i].toString().trim()
              : '';
        }

        resultado.add(mapa);
      }

      return resultado;
    } catch (erro) {
      throw Exception('Erro ao ler $caminho: $erro');
    }
  }

  double? _coordenada(String? valor) {
    if (valor == null || valor.trim().isEmpty) return null;
    return double.tryParse(valor.trim().replaceAll(',', '.'));
  }

  Future<void> carregarItinerarios() async {
    final registros = await _lerCsv('itinerarios.csv');

    final ordenados = [...registros]..sort((a, b) =>
        (int.tryParse(a['sequencia'] ?? '') ?? 0)
            .compareTo(int.tryParse(b['sequencia'] ?? '') ?? 0));

    final tracados = <String, List<LatLng>>{};
    final paradas = <String, List<LatLng>>{};
    final idsParadas = <String, Set<String>>{};

    for (final r in ordenados) {
      final linha = r['id_linha'] ?? '';
      final lat = _coordenada(r['latitude']);
      final lon = _coordenada(r['longitude']);
      if (linha.isEmpty || lat == null || lon == null) continue;

      final ehParada = r['tipo_registro'] == 'parada';
      (ehParada ? paradas : tracados)
          .putIfAbsent(linha, () => [])
          .add(LatLng(lat, lon));

      final idPonto = (r['id_ponto'] ?? '').trim();
      if (ehParada && idPonto.isNotEmpty) {
        idsParadas.putIfAbsent(linha, () => <String>{}).add(idPonto);
      }
    }

    itinerarios = {
      for (final id in {...tracados.keys, ...paradas.keys})
        id: ItinerarioLinha(
          idLinha: id,
          tracado: tracados[id] ?? const [],
          paradas: paradas[id] ?? const [],
          idsParadas: idsParadas[id] ?? <String>{},
        ),
    };
  }

  /// Linhas (do itinerarios.csv) que passam pelo ponto/terminal informado.
  List<String> linhasDoPonto(String idPonto) {
    return itinerarios.values
        .where((i) => i.idsParadas.contains(idPonto))
        .map((i) => i.idLinha)
        .toList()
      ..sort();
  }

  Future<void> carregarBaseOnibus() async {
    final dadosPontos = await _lerCsv('pontos_onibus.csv');
    final dadosLinhas = await _lerCsv('linhas_onibus.csv');
    final dadosPlataformas = await _lerCsv('plataformas_terminal.csv');

    pontos = dadosPontos.map((dados) {
      return PontoOnibus(
        id: dados['id_ponto'] ?? '',
        nome: dados['nome'] ?? '',
        latitude: _coordenada(dados['latitude']),
        longitude: _coordenada(dados['longitude']),
        bairro: dados['bairro'] ?? '',
        tipo: dados['tipo'] ?? '',
        fonte: dados['fonte'] ?? '',
        linhasReferenciadas: dados['linhas_referenciadas'] ?? '',
        status: dados['status_validacao'] ?? '',
        observacoes: dados['observacoes'] ?? '',
        precisao: dados['precisao'] ?? '',
        fonteCoordenada: dados['fonte_coordenada'] ?? '',
      );
    }).toList();

    linhas = dadosLinhas.map((dados) {
      return LinhaOnibus(
        numero: dados['id_linha'] ?? '',
        descricao: dados['descricao_referencia'] ?? '',
        fonte: dados['fonte'] ?? '',
        pontoAtendimento: dados['ponto_de_atendimento_identificado'] ?? '',
        status: dados['status'] ?? '',
      );
    }).toList();

    await carregarItinerarios();

    plataformas = dadosPlataformas.map((dados) {
      final textoLinhas = dados['linhas_referenciadas'] ?? '';
      final listaLinhas = textoLinhas
          .split('|')
          .map((linha) => linha.trim())
          .where((linha) => linha.isNotEmpty)
          .toList();

      return PlataformaTerminal(
        idPlataforma: dados['id_plataforma'] ?? '',
        idTerminal: dados['id_terminal'] ?? '',
        terminal: dados['terminal'] ?? '',
        corPlataforma: dados['cor_plataforma'] ?? '',
        direcaoReferencia: dados['direcao_referencia'] ?? '',
        linhasReferenciadas: listaLinhas,
        idMoovit: dados['id_moovit'] ?? '',
        urlMoovit: dados['url_moovit'] ?? '',
        fonteIdentificacao: dados['fonte_identificacao'] ?? '',
        statusValidacao: dados['status_validacao'] ?? '',
        observacoes: dados['observacoes'] ?? '',
      );
    }).toList();
  }

  List<PlataformaTerminal> buscarPlataformasPorLinha(String numeroLinha) {
    return plataformas
        .where((plataforma) => plataforma.atendeLinha(numeroLinha))
        .toList();
  }
}
class ItinerarioLinha {
  final String idLinha;
  final List<LatLng> tracado;   // tipo_registro = tracado
  final List<LatLng> paradas;   // tipo_registro = parada
  final Set<String> idsParadas; // ids dos pontos/terminais que a linha atende

  const ItinerarioLinha({
    required this.idLinha,
    required this.tracado,
    required this.paradas,
    required this.idsParadas,
  });
}