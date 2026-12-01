
import 'package:flutter_test/flutter_test.dart';
import 'package:wazebus_alpha/servicos/dados_historicos.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Deve carregar todos os arquivos históricos', () async {
    final dados = await DadosHistoricos.carregarTodos();

    // Confirma que os seis arquivos foram carregados.
    expect(dados.length, 6);

    print('\n===== BASE HISTÓRICA 2015 =====');

    for (final entrada in dados.entries) {
      final nomeArquivo = entrada.key;
      final linhas = entrada.value;

      // Verifica se o arquivo possui conteúdo.
      expect(linhas, isNotEmpty);

      print('\nArquivo: $nomeArquivo');
      print('Quantidade de registros: ${linhas.length - 1}');
      print('Cabeçalho: ${linhas.first}');
    }

    print('\n===== TESTE CONCLUÍDO =====');
  });
}
