@echo off
setlocal
set "VS=C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"
set "CMAKE=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
set "NINJA=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja"
set "SRC=E:\LABORATORIA IA\CONTENEDOR OVERLEY\np2kai-altb"

call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
if errorlevel 1 (
  echo ERROR: vcvars64.bat fallo
  exit /b 1
)
set "PATH=%NINJA%;%PATH%"

where cl
if errorlevel 1 (
  echo ERROR: cl no esta en PATH
  exit /b 1
)

"%CMAKE%" -S "%SRC%" -B "%SRC%\build-local" -G Ninja ^
  -DCMAKE_BUILD_TYPE=RelWithDebInfo ^
  -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake ^
  -DVCPKG_TARGET_TRIPLET=x64-windows-static ^
  -DPKG_CONFIG_EXECUTABLE=C:/vcpkg/downloads/tools/msys2/d5586eb050429df1/mingw64/bin/pkg-config.exe ^
  -DCMAKE_C_FLAGS=/D_WINDOWS ^
  -DCMAKE_CXX_FLAGS=/D_WINDOWS ^
  -DBUILD_I286=OFF ^
  -DUSE_SDL2=OFF
exit /b %errorlevel%
