@echo off
rem Double-click to start Book Worms at home. Keep the window open, or close it to stop.
title Book Worms at home
cd /d "%~dp0"
where node >nul 2>nul
if errorlevel 1 (
  echo Book Worms at home needs Node.js. Install it from the page that just opened, then start this again.
  start "" "https://nodejs.org/en/download"
  pause
  exit /b 1
)
node server.mjs
pause
