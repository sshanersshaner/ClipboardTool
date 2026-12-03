@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "result=1"

pushd "%~dp0"
if errorlevel 1 goto finish

echo Building ClipboardTool...
set "compiler=%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%compiler%" (
    echo Error: .NET Framework C# compiler was not found. 1>&2
    goto cleanup
)

set "refroot=%ProgramFiles(x86)%\Reference Assemblies\Microsoft\Framework\.NETFramework"
for %%V in (v4.7.2 v4.8 v4.7.1) do (
    if exist "%refroot%\%%V\PresentationFramework.dll" (
        set "refs=%refroot%\%%V"
        goto compile
    )
)
echo Error: Install the .NET Framework 4.7.2, 4.8, or 4.7.1 Developer Pack. 1>&2
goto cleanup

:compile
"%compiler%" /nologo /target:winexe /win32icon:app.ico /out:ClipboardTool.exe ^
    /reference:"%refs%\PresentationFramework.dll" /reference:"%refs%\PresentationCore.dll" ^
    /reference:"%refs%\WindowsBase.dll" /reference:"%refs%\System.Xaml.dll" ^
    /reference:Tesseract.dll App.cs MainWindow.cs
set "result=%errorlevel%"
if "%result%"=="0" (
    echo Built "%CD%\ClipboardTool.exe".
) else (
    echo Build failed with exit code %result%. 1>&2
)

:cleanup
popd
:finish
if /i not "%~1"=="--no-pause" pause
exit /b %result%
