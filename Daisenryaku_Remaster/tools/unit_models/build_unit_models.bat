@echo off
rem Rebuilds the Blender unit models in Assets\Models\Units.
rem Needs Python 3.13 (https://www.python.org). The first run installs
rem Blender's Python module (about 400 MB).
rem   build_unit_models.bat            all units (takes a while)
rem   build_unit_models.bat "T-90M"    just one unit
cd /d "%~dp0"
py -3.13 -c "import bpy" 2>nul || py -3.13 -m pip install bpy
py -3.13 build_unit_models.py %*
pause
