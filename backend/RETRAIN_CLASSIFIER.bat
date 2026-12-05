@echo off
setlocal
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  py -3 -m venv .venv
  if errorlevel 1 goto failed
)
.venv\Scripts\python.exe -m pip install -r requirements.txt
if errorlevel 1 goto failed

echo [1/2] Melatih model dari expense_training.csv...
.venv\Scripts\python.exe train_classifier.py
if errorlevel 1 goto failed

echo [2/2] Mengevaluasi pada expense_independent_test.csv...
.venv\Scripts\python.exe evaluate_classifier.py
if errorlevel 1 goto failed

echo Model dan laporan evaluasi berhasil diperbarui.
pause
exit /b 0

:failed
echo Pelatihan/evaluasi gagal. Periksa pesan error di atas.
pause
exit /b 1
