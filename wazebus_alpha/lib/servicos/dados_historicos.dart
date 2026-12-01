
import 'package:flutter/services.dart';
import 'package:csv/csv.dart';

class DadosHistoricos {
  // Caminho principal dos arquivos históricos.
  static const String pasta =
      'assets/dados de transporte/historico/2015/';

  // Arquivos que fazem parte da base histórica.
  static const List<String> arquivos = [
    'empresas.csv',
    'fontes.csv',
    'linhas_por_regiao.csv',
    'frota_por_tipo.csv',
    'rede_proposta_2015.csv',
    'sugestoes_transporte.csv',
  ];

  // Método responsável por carregar qualquer CSV.
  static Future<List<List<dynamic>>> carregarCsv(
      String nomeArquivo,
      ) async {
    final conteudo = await rootBundle.loadString(
      '$pasta$nomeArquivo',
    );

    final conversor = Csv(fieldDelimiter: ',');

    return conversor.decode(conteudo);
  }

  // Carrega todos os arquivos de uma só vez.
  static Future<Map<String, List<List<dynamic>>>> carregarTodos() async {
    final Map<String, List<List<dynamic>>> dados = {};

    for (final arquivo in arquivos) {
      dados[arquivo] = await carregarCsv(arquivo);
    }

    return dados;
  }

  // Mantém a possibilidade de carregar somente empresas.
  static Future<List<List<dynamic>>> carregarEmpresas() async {
    return carregarCsv('empresas.csv');
  }
}
