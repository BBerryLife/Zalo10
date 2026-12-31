@echo off
rem Run once from a BB10 NDK command prompt (after bbndk-env), before packaging the BAR.
cd /d "%~dp0"
qcc -Vgcc_ntoarmv7le -O2 -Wc,-std=gnu99 -I"%QNX_TARGET%/usr/include/freetype2" lockscreen_call.c -o ../lockscreen_call -lscreen -limg -lfreetype -lm || exit /b 1
qcc -Vgcc_ntoarmv7le -O2 lockscreen_spawn.c -o ../lockscreen_spawn || exit /b 1
echo Done: voice\lockscreen_call, voice\lockscreen_spawn
