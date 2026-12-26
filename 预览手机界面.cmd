@echo off
cd /d "%~dp0"
where py >nul 2>nul && (py preview_server.py & goto :end)
where python >nul 2>nul && (python preview_server.py & goto :end)
"C:\Users\Administrator\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe" preview_server.py
:end
pause
