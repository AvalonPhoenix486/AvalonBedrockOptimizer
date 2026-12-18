# Concluir a importacao pelo celular

1. Abra a aba Code deste repositorio.
2. Toque em Add file e depois Upload files.
3. Envie somente AvalonBedrockOptimizer_export_2026-12-17.zip para a raiz do repositorio.
4. Confirme o commit do upload na branch main.
5. Abra a aba Actions, selecione Importar recuperacao do Avalon e toque em Run workflow.
6. Aguarde o workflow terminar. Ele verifica o SHA-256 do ZIP, as 94 entradas do manifesto, extrai a base v0.1.1 para a raiz e publica o historico recuperado em uma branch separada.

O MANIFESTO_EXPORTACAO.csv e o RELATORIO_EXPORTACAO.md ja estao neste repositorio. Nao envie esses dois novamente.

Importante: o hotfix A/B nao sera aplicado a main. O bundle recuperado sera publicado em recovered-sandbox-history, com tags recovered-sandbox-base-v0.1.1 e recovered-sandbox-hotfix-windows-a. A validacao real no Windows 5.1 sera executada por outro workflow depois da importacao.
