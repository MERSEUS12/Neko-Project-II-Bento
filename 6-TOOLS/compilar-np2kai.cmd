@echo off
setlocal
set "VS=C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"
set "CMAKE=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
set "NINJA=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja"
set "SRC=E:\LABORATORIA IA\CONTENEDOR OVERLEY\np2kai-altb"

call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
if errorlevel 1 exit /b 1
set "PATH=%NINJA%;%PATH%"

"%CMAKE%" --build "%SRC%\build-local" --target NP21kai_windows --parallel
exit /b %errorlevel%
