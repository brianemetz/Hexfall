@echo off
rem Downloads the CC0 ground photo textures (Poly Haven, polyhaven.com) used by the 3D map.
rem Run once, then open the project in Godot so it imports them.
setlocal
set "DEST=%~dp0..\Assets\Textures\Terrain"
if not exist "%DEST%" mkdir "%DEST%"
set "BASE=https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k"
set FAILED=0

for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_grass_rock_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_grass_rock_%%K_1k.jpg" "%BASE%/aerial_grass_rock/aerial_grass_rock_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_beach_01_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_beach_01_%%K_1k.jpg" "%BASE%/aerial_beach_01/aerial_beach_01_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_rocks_02_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_rocks_02_%%K_1k.jpg" "%BASE%/aerial_rocks_02/aerial_rocks_02_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\snow_02_%%K_1k.jpg" curl -fsSL -o "%DEST%\snow_02_%%K_1k.jpg" "%BASE%/snow_02/snow_02_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\concrete_floor_02_%%K_1k.jpg" curl -fsSL -o "%DEST%\concrete_floor_02_%%K_1k.jpg" "%BASE%/concrete_floor_02/concrete_floor_02_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_mud_1_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_mud_1_%%K_1k.jpg" "%BASE%/aerial_mud_1/aerial_mud_1_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_ground_rock_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_ground_rock_%%K_1k.jpg" "%BASE%/aerial_ground_rock/aerial_ground_rock_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\coast_sand_rocks_02_%%K_1k.jpg" curl -fsSL -o "%DEST%\coast_sand_rocks_02_%%K_1k.jpg" "%BASE%/coast_sand_rocks_02/coast_sand_rocks_02_%%K_1k.jpg" || set FAILED=1
)
for %%K in (diff nor_gl rough) do (
  if not exist "%DEST%\aerial_asphalt_01_%%K_1k.jpg" curl -fsSL -o "%DEST%\aerial_asphalt_01_%%K_1k.jpg" "%BASE%/aerial_asphalt_01/aerial_asphalt_01_%%K_1k.jpg" || set FAILED=1
)

if %FAILED%==1 (
  echo Some textures failed to download. Check your connection and run this again.
) else (
  echo Done. Open the project in Godot to import the textures.
)
pause
