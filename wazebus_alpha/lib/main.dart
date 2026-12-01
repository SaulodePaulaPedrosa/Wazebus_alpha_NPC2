import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'dados_onibus.dart';

void main() {
  runApp(const WazeBusApp());
}

class WazeBusApp extends StatelessWidget {
  const WazeBusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'WazeBus',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087E8B),
        ),
        useMaterial3: true,
      ),
      home: const TelaInicial(),
    );
  }
}

// =====================================================
// SUGESTÃO DE ENDEREÇO (busca de origem e destino)
// =====================================================

class SugestaoEndereco {
  final String nome;
  final LatLng ponto;
  final bool ehPontoDaBase;

  const SugestaoEndereco({
    required this.nome,
    required this.ponto,
    this.ehPontoDaBase = false,
  });
}

// =====================================================
// TELA PRINCIPAL
// =====================================================

class TelaInicial extends StatefulWidget {
  const TelaInicial({super.key});

  @override
  State<TelaInicial> createState() => _TelaInicialState();
}

class _TelaInicialState extends State<TelaInicial> {
  final TextEditingController partidaController = TextEditingController();
  final TextEditingController destinoController = TextEditingController();
  final MapController mapaController = MapController();

  LatLng? origem;
  LatLng? destino;

  bool pesquisando = false;
  bool carregandoBase = true;
  String? erroBase;

  // Linha cujo trajeto está desenhado no mapa.
  String? linhaSelecionada;

  // Sugestões de endereço para os campos de partida e destino.
  List<SugestaoEndereco> sugestoes = [];
  bool sugestoesDaPartida = true;
  bool buscandoSugestoes = false;

  // Zoom atual do mapa: paradas e plataformas só aparecem de perto.
  double zoomAtual = 13;
  static const double zoomMostrarParadas = 15;

  static const List<Color> _coresLinhas = [
    Color(0xFFE03131), // vermelho
    Color(0xFF1971C2), // azul
    Color(0xFF2F9E44), // verde
    Color(0xFFF08C00), // laranja
    Color(0xFF9C36B5), // roxo
    Color(0xFF0C8599), // turquesa
    Color(0xFFC2255C), // rosa
    Color(0xFF5F3DC4), // índigo
  ];

  List<PontoOnibus> pontosOnibus = [];
  List<LinhaOnibus> linhasOnibus = [];
  List<PlataformaTerminal> plataformasTerminal = [];

  final DadosOnibus dadosOnibus = DadosOnibus();

  @override
  void initState() {
    super.initState();
    carregarBaseOnibus();
  }

  // =====================================================
  // 1. LEITURA DOS ARQUIVOS CSV
  // =====================================================

  Future<void> carregarBaseOnibus() async {
    if (mounted) {
      setState(() {
        carregandoBase = true;
        erroBase = null;
      });
    }

    try {
      await dadosOnibus.carregarBaseOnibus();

      if (!mounted) return;

      setState(() {
        pontosOnibus = dadosOnibus.pontos;
        linhasOnibus = dadosOnibus.linhas;
        plataformasTerminal = dadosOnibus.plataformas;
        carregandoBase = false;
        erroBase = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        carregandoBase = false;
        erroBase = e.toString();
      });

      debugPrint('Erro ao carregar os CSVs: $e');
    }
  }

  List<LinhaOnibus> linhasDoPonto(PontoOnibus ponto) {
    // A associação principal usa os códigos da coluna
    // linhas_referenciadas do pontos_onibus.csv.
    // Assim não dependemos de os nomes dos pontos serem escritos
    // exatamente iguais nos dois arquivos.
    final codigosDoPonto = ponto.numerosLinhas.toSet();

    return linhasOnibus
        .where((linha) => codigosDoPonto.contains(linha.numero.trim()))
        .toList();
  }

  // =====================================================
  // 2. MENSAGENS
  // =====================================================

  void mostrarMensagem(String mensagem) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  // =====================================================
  // 3. LOCALIZAÇÃO ATUAL PELO GPS
  // =====================================================

  Future<void> obterLocalizacaoAtual() async {
    try {
      final bool servicoAtivo =
      await Geolocator.isLocationServiceEnabled();

      if (!mounted) return;

      if (!servicoAtivo) {
        mostrarMensagem('Ative a localização do aparelho.');
        return;
      }

      LocationPermission permissao = await Geolocator.checkPermission();

      if (!mounted) return;

      if (permissao == LocationPermission.denied) {
        permissao = await Geolocator.requestPermission();
      }

      if (!mounted) return;

      if (permissao == LocationPermission.denied ||
          permissao == LocationPermission.deniedForever) {
        mostrarMensagem('Permissão de localização não concedida.');
        return;
      }

      final Position posicao = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      if (!mounted) return;

      final LatLng pontoAtual = LatLng(
        posicao.latitude,
        posicao.longitude,
      );

      setState(() {
        origem = pontoAtual;
        destino = null;
        partidaController.text = 'Minha localização';
        destinoController.clear();
        sugestoes = [];
      });

      mapaController.move(pontoAtual, 16);
      mostrarMensagem('Localização encontrada!');
    } catch (e) {
      if (!mounted) return;

      mostrarMensagem(
        'Não foi possível obter a localização. Tente novamente.',
      );

      debugPrint('Erro ao obter localização: $e');
    }
  }

  // =====================================================
  // 4. PESQUISA DE ENDEREÇOS PELO OPENSTREETMAP
  // =====================================================

  Future<LatLng?> buscarEndereco(String endereco) async {
    final url = Uri.https(
      'nominatim.openstreetmap.org',
      '/search',
      {
        'q': '$endereco, Manaus, Amazonas, Brasil',
        'format': 'jsonv2',
        'limit': '1',
      },
    );

    try {
      final resposta = await http.get(
        url,
        headers: {
          'User-Agent': 'WazeBus/1.0 (aplicativo de transporte)',
        },
      ).timeout(const Duration(seconds: 10));

      if (resposta.statusCode == 200) {
        final resultados = jsonDecode(resposta.body) as List;

        if (resultados.isNotEmpty) {
          final latitude = double.parse(resultados[0]['lat'] as String);
          final longitude = double.parse(resultados[0]['lon'] as String);

          return LatLng(latitude, longitude);
        }
      } else {
        debugPrint(
          'Erro na pesquisa: HTTP ${resposta.statusCode}',
        );
      }
    } catch (e) {
      debugPrint('Erro ao buscar endereço: $e');
    }

    return null;
  }

  // -----------------------------------------------------
  // 4.1 SUGESTÕES DE ENDEREÇO
  // Enquanto o usuário digita: só terminais e estações da base
  // (sem internet). Ao tocar na lupa ou apertar Enter: busca
  // online no Nominatim (a política dele não permite autocompletar
  // a cada letra digitada).
  // -----------------------------------------------------

  List<SugestaoEndereco> sugestoesLocais(String texto) {
    final t = texto.toLowerCase().trim();
    if (t.length < 2) return [];

    return pontosOnibus
        .where((p) =>
    p.possuiCoordenadas &&
        (p.tipo == 'terminal_integracao' || p.tipo == 'estacao') &&
        p.nome.toLowerCase().contains(t))
        .take(5)
        .map((p) => SugestaoEndereco(
      nome: p.nome,
      ponto: p.coordenada!,
      ehPontoDaBase: true,
    ))
        .toList();
  }

  Future<List<SugestaoEndereco>> buscarSugestoesOnline(String texto) async {
    final url = Uri.https(
      'nominatim.openstreetmap.org',
      '/search',
      {
        'q': '$texto, Manaus, Amazonas, Brasil',
        'format': 'jsonv2',
        'limit': '5',
        'countrycodes': 'br',
      },
    );

    try {
      final resposta = await http.get(
        url,
        headers: {'User-Agent': 'WazeBus/1.0 (aplicativo de transporte)'},
      ).timeout(const Duration(seconds: 10));

      if (resposta.statusCode != 200) return [];

      final lista = jsonDecode(resposta.body) as List;
      return lista.map((r) {
        final nome = (r['display_name'] as String)
            .split(',')
            .take(3)
            .join(',')
            .trim();
        return SugestaoEndereco(
          nome: nome,
          ponto: LatLng(
            double.parse(r['lat'] as String),
            double.parse(r['lon'] as String),
          ),
        );
      }).toList();
    } catch (e) {
      debugPrint('Erro ao buscar sugestões: $e');
      return [];
    }
  }

  void atualizarSugestoesLocais(String texto, {required bool daPartida}) {
    setState(() {
      sugestoesDaPartida = daPartida;
      sugestoes = sugestoesLocais(texto);
    });
  }

  Future<void> pesquisarSugestoes(String texto,
      {required bool daPartida}) async {
    if (texto.trim().length < 3) {
      mostrarMensagem('Digite pelo menos 3 letras para pesquisar.');
      return;
    }

    setState(() {
      sugestoesDaPartida = daPartida;
      buscandoSugestoes = true;
    });

    final online = await buscarSugestoesOnline(texto);
    if (!mounted) return;

    setState(() {
      sugestoes = [...sugestoesLocais(texto), ...online];
      buscandoSugestoes = false;
    });

    if (sugestoes.isEmpty) {
      mostrarMensagem('Nenhum resultado. Tente outro nome ou endereço.');
    }
  }

  void escolherSugestao(SugestaoEndereco s) {
    setState(() {
      if (sugestoesDaPartida) {
        partidaController.text = s.nome;
        origem = s.ponto;
      } else {
        destinoController.text = s.nome;
        destino = s.ponto;
      }
      sugestoes = [];
    });

    mapaController.move(s.ponto, 15);
    FocusScope.of(context).unfocus();
  }

  Widget construirSugestoes(bool daPartida) {
    if (sugestoes.isEmpty || sugestoesDaPartida != daPartida) {
      return const SizedBox.shrink();
    }

    return Card(
      margin: const EdgeInsets.only(top: 4),
      child: Column(
        children: sugestoes
            .map((s) => ListTile(
          dense: true,
          leading: Icon(
            s.ehPontoDaBase ? Icons.directions_bus : Icons.place,
          ),
          title: Text(
            s.nome,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => escolherSugestao(s),
        ))
            .toList(),
      ),
    );
  }

  // =====================================================
  // 5. PESQUISA DA ORIGEM E DO DESTINO
  // =====================================================

  Future<void> pesquisarTrajeto() async {
    final partida = partidaController.text.trim();
    final destinoTexto = destinoController.text.trim();

    if (partida.isEmpty || destinoTexto.isEmpty) {
      mostrarMensagem('Informe a partida e o destino.');
      return;
    }

    setState(() {
      pesquisando = true;
    });

    try {
      LatLng? pontoOrigem = origem;
      LatLng? pontoDestino = destino;

      bool pesquisouOrigem = false;

      if (pontoOrigem == null) {
        pontoOrigem = await buscarEndereco(partida);
        pesquisouOrigem = true;
      }

      if (!mounted) return;

      if (pontoDestino == null) {
        if (pesquisouOrigem) {
          // O Nominatim recomenda limitar a frequência das consultas.
          await Future<void>.delayed(const Duration(seconds: 1));
        }

        pontoDestino = await buscarEndereco(destinoTexto);
      }

      if (!mounted) return;

      if (pontoOrigem == null || pontoDestino == null) {
        mostrarMensagem(
          'Não foi possível localizar um dos endereços. '
              'Tente informar um endereço mais completo.',
        );
        return;
      }

      setState(() {
        origem = pontoOrigem;
        destino = pontoDestino;
      });

      mapaController.move(pontoOrigem, 14);

      mostrarMensagem(
        'Origem e destino encontrados no mapa!',
      );
    } catch (e) {
      if (!mounted) return;

      mostrarMensagem('Ocorreu um erro ao pesquisar os endereços.');
      debugPrint('Erro ao pesquisar trajeto: $e');
    } finally {
      if (mounted) {
        setState(() {
          pesquisando = false;
        });
      }
    }
  }

  // =====================================================
  // 6. MARCADORES DOS PONTOS DA BASE PILOTO
  // =====================================================

  // Cor fixa de cada linha, pela ordem alfabética dos nomes.
  Color corDaLinha(String id) {
    final ids = dadosOnibus.itinerarios.keys.toList()..sort();
    final i = ids.indexOf(id);
    return _coresLinhas[(i < 0 ? 0 : i) % _coresLinhas.length];
  }

  // Terminais e estações sempre aparecem; paradas e plataformas
  // só quando o mapa está com zoom próximo.
  bool visivelNoZoom(String tipo) {
    if (tipo == 'terminal_integracao' || tipo == 'estacao') return true;
    return zoomAtual >= zoomMostrarParadas;
  }

  // Painel que lista as linhas que passam pelo ponto tocado.
  void mostrarLinhasDoPonto(PontoOnibus ponto) {
    final linhas = dadosOnibus.linhasDoPonto(ponto.id);

    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ponto.nome,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(ponto.tipo),
            const SizedBox(height: 12),
            if (linhas.isEmpty)
              const Text('Nenhuma linha cadastrada para este ponto ainda.')
            else
              Wrap(
                spacing: 8,
                children: linhas
                    .map((l) => ActionChip(
                  label: Text('Linha $l'),
                  onPressed: () {
                    Navigator.pop(context);
                    setState(() => linhaSelecionada = l);
                  },
                ))
                    .toList(),
              ),
          ],
        ),
      ),
    );
  }

  List<Marker> criarMarcadoresOnibus() {
    return pontosOnibus
        .where((p) => p.possuiCoordenadas && visivelNoZoom(p.tipo))
        .map((ponto) {
      IconData icone;
      Color cor;
      double tamanho;

      switch (ponto.tipo) {
        case 'terminal_integracao':
          icone = Icons.transfer_within_a_station;
          cor = const Color(0xFFD9480F); // laranja
          tamanho = 44;
          break;
        case 'estacao':
          icone = Icons.directions_transit_filled;
          cor = const Color(0xFF6741D9); // roxo
          tamanho = 38;
          break;
        case 'plataforma':
          icone = Icons.signpost;
          cor = const Color(0xFF2B8A3E); // verde
          tamanho = 30;
          break;
        default: // ponto_de_onibus, parada_com_abrigo
          icone = Icons.directions_bus;
          cor = const Color(0xFF087E8B);
          tamanho = 22;
      }

      return Marker(
        point: ponto.coordenada!,
        width: tamanho + 12,
        height: tamanho + 12,
        child: GestureDetector(
          onTap: () => mostrarLinhasDoPonto(ponto),
          child: Tooltip(
            message: [
              ponto.nome,
              '(${ponto.tipo})',
              if (ponto.precisao.isNotEmpty) 'Precisão: ${ponto.precisao}',
              if (ponto.status.isNotEmpty) 'Validação: ${ponto.status}',
            ].join('\n'),
            child: Icon(icone, color: cor, size: tamanho),
          ),
        ),
      );
    }).toList();
  }

  // =====================================================
  // 7. LISTA DE REFERÊNCIAS DA BASE PILOTO
  // =====================================================

  Widget construirListaPontos() {
    final totalComCoordenadas =
        pontosOnibus.where((ponto) => ponto.possuiCoordenadas).length;

    final totalSemCoordenadas =
        pontosOnibus.length - totalComCoordenadas;

    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        leading: const Icon(
          Icons.directions_bus_filled,
          color: Color(0xFF087E8B),
        ),
        title: const Text(
          'Pontos da base piloto',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${pontosOnibus.length} referências • '
              '$totalComCoordenadas no mapa • '
              '$totalSemCoordenadas sem coordenadas',
        ),
        children: [
          if (pontosOnibus.isEmpty)
            const ListTile(
              title: Text('Nenhum ponto foi carregado.'),
            ),
          ...pontosOnibus.map((ponto) {
            final linhas = linhasDoPonto(ponto);
            final plataformasDoTerminal = plataformasTerminal
                .where((plataforma) => plataforma.idTerminal == ponto.id)
                .toList();

            return ListTile(
              leading: Icon(
                ponto.possuiCoordenadas
                    ? Icons.location_on
                    : Icons.location_searching,
                color: ponto.possuiCoordenadas
                    ? Colors.green
                    : Colors.orange,
              ),
              title: Text(ponto.nome),
              subtitle: Text(
                [
                  'Código: ${ponto.id} • Bairro: ${ponto.bairro}',
                  'Precisão geográfica: ${ponto.precisao.isNotEmpty ? ponto.precisao : 'não informada'}',
                  'Validação: ${ponto.status.isNotEmpty ? ponto.status : 'não informada'}',
                  ponto.possuiCoordenadas
                      ? 'Coordenadas cadastradas'
                      : 'Sem coordenadas: não aparece como marcador no mapa',
                  if (ponto.fonte.isNotEmpty)
                    'Fonte da identificação: ${ponto.fonte}',
                  if (ponto.fonteCoordenada.isNotEmpty)
                    'Fonte da coordenada: ${ponto.fonteCoordenada}',
                  if (ponto.observacoes.isNotEmpty)
                    'Observação: ${ponto.observacoes}',
                  if (linhas.isNotEmpty)
                    'Linhas relacionadas: ${linhas.map((linha) => linha.numero).join(', ')}',
                  if (plataformasDoTerminal.isNotEmpty)
                    'Plataformas de referência: ${plataformasDoTerminal.map((plataforma) => plataforma.corPlataforma).join(', ')}',
                  if (plataformasDoTerminal.isNotEmpty)
                    'Associações pendentes de confirmação; consulte a referência antes do embarque.',
                ].join('\n'),
                maxLines: 10,
                overflow: TextOverflow.ellipsis,
              ),
              isThreeLine: false,
              onTap: ponto.coordenada == null
                  ? null
                  : () {
                mapaController.move(ponto.coordenada!, 17);
              },
            );
          }),
        ],
      ),
    );
  }

  // =====================================================
  // 8. LIBERAÇÃO DOS RECURSOS
  // =====================================================

  @override
  void dispose() {
    partidaController.dispose();
    destinoController.dispose();
    mapaController.dispose();
    super.dispose();
  }

  // =====================================================
  // 9. INTERFACE DO APLICATIVO
  // =====================================================

  @override
  Widget build(BuildContext context) {
    final totalComCoordenadas =
        pontosOnibus.where((ponto) => ponto.possuiCoordenadas).length;

    final itinerarioAtual = linhaSelecionada == null
        ? null
        : dadosOnibus.itinerarios[linhaSelecionada];

    final idsLinhas = dadosOnibus.itinerarios.keys.toList()..sort();

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFF087E8B),
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.directions_bus, size: 30),
            SizedBox(width: 10),
            Text(
              'WazeBus',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Seu caminho por Manaus',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Planeje seu trajeto e consulte as referências '
                    'de transporte público do Centro.',
                style: TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 24),

              // CAMPO DE ORIGEM
              TextField(
                controller: partidaController,
                textInputAction: TextInputAction.search,
                onChanged: (valor) {
                  origem = null;
                  atualizarSugestoesLocais(valor, daPartida: true);
                },
                onSubmitted: (valor) =>
                    pesquisarSugestoes(valor, daPartida: true),
                decoration: InputDecoration(
                  labelText: 'Local de partida',
                  hintText: 'Ex.: Teatro Amazonas',
                  prefixIcon: const Icon(Icons.trip_origin),
                  suffixIcon: IconButton(
                    icon: (buscandoSugestoes && sugestoesDaPartida)
                        ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : const Icon(Icons.search),
                    onPressed: () => pesquisarSugestoes(
                      partidaController.text,
                      daPartida: true,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
              construirSugestoes(true),
              const SizedBox(height: 8),

              // BOTÃO GPS
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: pesquisando ? null : obterLocalizacaoAtual,
                  icon: const Icon(Icons.my_location),
                  label: const Text('Usar minha localização'),
                ),
              ),
              const SizedBox(height: 16),

              // CAMPO DE DESTINO
              TextField(
                controller: destinoController,
                textInputAction: TextInputAction.search,
                onChanged: (valor) {
                  destino = null;
                  atualizarSugestoesLocais(valor, daPartida: false);
                },
                onSubmitted: (valor) =>
                    pesquisarSugestoes(valor, daPartida: false),
                decoration: InputDecoration(
                  labelText: 'Destino',
                  hintText: 'Ex.: Manauara Shopping',
                  prefixIcon: const Icon(Icons.location_on),
                  suffixIcon: IconButton(
                    icon: (buscandoSugestoes && !sugestoesDaPartida)
                        ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : const Icon(Icons.search),
                    onPressed: () => pesquisarSugestoes(
                      destinoController.text,
                      daPartida: false,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
              construirSugestoes(false),
              const SizedBox(height: 16),

              // BOTÃO DE PESQUISA
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: pesquisando ? null : pesquisarTrajeto,
                  icon: pesquisando
                      ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                      : const Icon(Icons.search),
                  label: Text(
                    pesquisando
                        ? 'Pesquisando endereços...'
                        : 'Pesquisar trajeto',
                  ),
                ),
              ),
              const SizedBox(height: 28),

              // TÍTULO DO MAPA
              const Text(
                'Mapa de Manaus',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),

              // SITUAÇÃO DA BASE DE DADOS
              if (carregandoBase)
                const LinearProgressIndicator()
              else if (erroBase != null)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.error_outline, color: Colors.red),
                    title: const Text('Não foi possível carregar os CSVs.'),
                    subtitle: Text(erroBase!),
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: carregarBaseOnibus,
                    ),
                  ),
                )
              else
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.info_outline,
                      color: Color(0xFF087E8B),
                    ),
                    title: Text(
                      '$totalComCoordenadas de ${pontosOnibus.length} '
                          'pontos cadastrados com coordenadas',
                    ),
                    subtitle: const Text(
                      'Terminais e estações aparecem sempre. Dê zoom '
                          'no mapa para ver paradas e plataformas.',
                    ),
                  ),
                ),

              const SizedBox(height: 12),

              // SELETOR DE LINHA (mostra o trajeto no mapa)
              if (!carregandoBase && idsLinhas.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  // A key força o campo a refletir mudanças feitas por
                  // código (por exemplo, ao tocar numa linha do painel).
                  key: ValueKey(linhaSelecionada),
                  initialValue: linhaSelecionada,
                  decoration: const InputDecoration(
                    labelText: 'Mostrar trajeto da linha',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: null,
                      child: Text('Ocultar trajeto'),
                    ),
                    ...idsLinhas.map(
                          (id) => DropdownMenuItem<String>(
                        value: id,
                        child: Text('Linha $id'),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => linhaSelecionada = v),
                ),
                const SizedBox(height: 12),
              ],

              // MAPA INTERATIVO
              SizedBox(
                height: 360,
                width: double.infinity,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: FlutterMap(
                    mapController: mapaController,
                    options: MapOptions(
                      initialCenter: const LatLng(-3.1190, -60.0217),
                      initialZoom: 13,

                      // Acompanha o zoom para mostrar ou esconder as paradas.
                      // O mapa só é redesenhado ao cruzar o zoom limite.
                      onPositionChanged: (camera, hasGesture) {
                        final mostrava = zoomAtual >= zoomMostrarParadas;
                        zoomAtual = camera.zoom;
                        if (mostrava != (zoomAtual >= zoomMostrarParadas)) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() {});
                          });
                        }
                      },

                      // Primeiro toque: origem.
                      // Segundo toque: destino.
                      // Próximo toque: reinicia a seleção.
                      onTap: (tapPosition, ponto) {
                        setState(() {
                          sugestoes = [];

                          if (origem == null || destino != null) {
                            origem = ponto;
                            destino = null;

                            partidaController.text =
                            '${ponto.latitude.toStringAsFixed(5)}, '
                                '${ponto.longitude.toStringAsFixed(5)}';

                            destinoController.clear();
                          } else {
                            destino = ponto;

                            destinoController.text =
                            '${ponto.latitude.toStringAsFixed(5)}, '
                                '${ponto.longitude.toStringAsFixed(5)}';
                          }
                        });
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName:
                        'com.example.wazebus_alpha',
                      ),

                      // TRAJETO DA LINHA ESCOLHIDA (antes dos marcadores,
                      // para os ícones ficarem por cima da linha)
                      if (itinerarioAtual != null) ...[
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: itinerarioAtual.tracado,
                              strokeWidth: 5,
                              color: corDaLinha(linhaSelecionada!),
                              borderStrokeWidth: 2,
                              borderColor: Colors.white,
                            ),
                          ],
                        ),
                        MarkerLayer(
                          markers: itinerarioAtual.paradas
                              .map(
                                (p) => Marker(
                              point: p,
                              width: 18,
                              height: 18,
                              child: const Icon(
                                Icons.circle,
                                size: 12,
                                color: Colors.white,
                                shadows: [
                                  Shadow(
                                    color: Colors.black54,
                                    blurRadius: 3,
                                  ),
                                ],
                              ),
                            ),
                          )
                              .toList(),
                        ),
                      ],

                      // PONTOS DA BASE PILOTO COM COORDENADAS
                      MarkerLayer(
                        markers: criarMarcadoresOnibus(),
                      ),

                      // ORIGEM E DESTINO ESCOLHIDOS PELO USUÁRIO
                      MarkerLayer(
                        markers: [
                          if (origem != null)
                            Marker(
                              point: origem!,
                              width: 45,
                              height: 45,
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.green,
                                size: 42,
                              ),
                            ),
                          if (destino != null)
                            Marker(
                              point: destino!,
                              width: 45,
                              height: 45,
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.red,
                                size: 42,
                              ),
                            ),
                        ],
                      ),

                      const RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution(
                            '© OpenStreetMap contributors',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // LISTA DOS PONTOS DA BASE
              if (carregandoBase)
                const Center(child: CircularProgressIndicator())
              else if (erroBase == null)
                construirListaPontos(),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}