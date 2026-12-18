@echo off
rem Unpacks the Blender unit models into Assets\Models\Units, then removes
rem the zips so they don't end up in git. Safe to run more than once.
cd /d "%~dp0\..\.."
if not exist "tools\unit_models\models_*.zip" (
  echo Models already installed.
  pause
  exit /b
)
for %%Z in (tools\unit_models\models_*.zip) do (
  powershell -NoProfile -Command "Expand-Archive -Force '%%Z' 'Assets\Models\Units'" && del "%%Z"
)
echo Done. Open the project in Godot so it imports the models (takes a minute or two the first time).
pause
