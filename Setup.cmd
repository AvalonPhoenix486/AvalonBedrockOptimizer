@echo off
REM Avalon Bedrock Optimizer - primeira execucao.
REM Roda scripts\Setup.ps1 ignorando a politica de execucao APENAS neste comando.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup.ps1"
echo.
echo Fim. Se houve erros, copie o texto acima e envie ao Claude.
pause
