@echo off
rem = r"""
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0"
set "PY="
for /f "delims=" %%p in ('where python 2^>nul') do if not defined PY call :TRY "%%~fp"
if not defined PY for /d %%d in ("%LOCALAPPDATA%\Programs\Python\Python3*") do if not defined PY call :TRY "%%~d\python.exe"
if not defined PY for /d %%d in ("%ProgramFiles%\Python3*") do if not defined PY call :TRY "%%~d\python.exe"
if not defined PY for /d %%d in ("C:\Python3*") do if not defined PY call :TRY "%%~d\python.exe"
if not defined PY goto NOPY
"%PY%" -x "%~f0" %*
set "RC=%ERRORLEVEL%"
popd
if not "%RC%"=="0" pause
exit /b %RC%

:TRY
set "CAND=%~1"
if not defined CAND goto :eof
echo %CAND% | findstr /i "WindowsApps" >nul && goto :eof
"%CAND%" -c "import sys" >nul 2>nul || goto :eof
set "PY=%CAND%"
goto :eof

:NOPY
echo.
echo   No se encontro Python 3.
echo.
echo   1. Instala Python desde  https://www.python.org/downloads/
echo   2. Marca "Add python.exe to PATH" durante la instalacion.
echo   3. Vuelve a abrir este archivo.
echo.
pause
popd
exit /b 1
"""
# -*- coding: utf-8 -*-
"""NEC PC-98 Launcher: interfaz + puente para NP2kai/NP21 (Windows) en UN solo archivo.
Doble clic en iniciar_pc98.bat (mismo codigo embebido) o: python pc98_launcher.py
Sin dependencias: solo Python 3.8+. Escucha unicamente en 127.0.0.1.
"""
import json, os, sys, re, io, html, time, shutil, zipfile, hashlib, subprocess, threading, webbrowser, glob, unicodedata
import ssl
import urllib.request
import urllib.error
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import unquote, urlparse, urljoin, urlencode, parse_qs, quote

INDEX_HTML = r'''<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>NEC PC-98 Emulador</title>
<style>
:root{color-scheme:dark;box-sizing:border-box;padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px);
--bg:#0a0d10;--bg2:#101519;--panel:#141a1f;--panel2:#1b232a;--line:#28323b;--tx:#e9eff3;--mut:#93a3b0;--ac:#22c55e;--ac2:#4ade80;--ok:#22c55e;--red:#ff4d5e;--ondark:#04220f}
*,*::before,*::after{box-sizing:inherit}
html,body{height:100%;margin:0}
body{background:#050709;color:var(--tx);font:14px/1.35 "Segoe UI",system-ui,-apple-system,Roboto,sans-serif;overflow:hidden}
button,select,input{font:inherit;color:inherit}
button{cursor:pointer}
:focus-visible{outline:2px solid var(--ac2);outline-offset:2px}
select,input{accent-color:var(--ac)}
.app{height:100%;min-height:560px;display:grid;grid-template-rows:40px 34px 1fr;background:linear-gradient(160deg,#0e1418,#06090b 60%);position:relative}
.title{display:flex;align-items:center;gap:10px;padding:0 14px;background:#090d10;border-bottom:1px solid var(--line);user-select:none;-webkit-app-region:drag}
.title .logo{color:var(--ac2);font-size:18px}.title b{font-weight:600}.title span{color:var(--mut)}
.title .sp{flex:1}.wc{display:flex;gap:4px;-webkit-app-region:no-drag}.wc button{width:36px;height:28px;background:none;border:0;border-radius:6px;font-size:15px}.wc button:hover{background:var(--panel2)}.wc .x:hover{background:#c42b3a}
.menubar{display:flex;gap:2px;padding:0 12px;align-items:center;border-bottom:1px solid #1c2530;position:relative}
.mi{position:relative}.mi>button{background:none;border:0;padding:6px 10px;border-radius:6px}.mi>button:hover,.mi.open>button{background:var(--panel2)}
.dd{display:none;position:absolute;top:100%;left:0;min-width:190px;background:var(--panel2);border:1px solid var(--line);border-radius:8px;padding:4px;z-index:50;box-shadow:0 10px 30px #000a}
.mi.open .dd{display:block}.dd button{display:block;width:100%;text-align:left;background:none;border:0;padding:7px 10px;border-radius:5px}.dd button:hover{background:var(--panel2)}
.body{display:grid;grid-template-columns:230px 1fr 360px;gap:0;min-height:0}
.side{padding:14px 14px 0;display:flex;flex-direction:column;min-height:0;background:linear-gradient(180deg,transparent 60%,#0b1114);position:relative}
.brand{padding:6px 4px 16px;font-weight:800;font-size:38px;line-height:.9;letter-spacing:-1px;display:flex;align-items:flex-end;gap:6px}
.brand i{display:block;width:70px;height:46px;background:linear-gradient(120deg,transparent 30%,var(--ac) 30% 45%,transparent 45% 55%,var(--ac2) 55% 70%,transparent 70%);margin-left:auto;transform:skewX(-10deg)}
.nav button{display:flex;align-items:center;gap:14px;width:100%;padding:11px 14px;background:none;border:0;border-radius:8px;color:#c6d3da;font-size:15.5px;text-align:left;margin-bottom:3px}
.nav button:hover{background:var(--panel2)}.nav button.on{background:var(--ac);color:var(--ondark);font-weight:600;box-shadow:0 0 0 1px #4ade8044,0 0 18px #22c55e33}
.nav .ic{width:22px;text-align:center;font-size:18px}.hr{height:1px;background:var(--line);margin:12px 6px}
.pc{display:none}
.main{padding:12px 14px;display:flex;flex-direction:column;gap:12px;min-width:0;min-height:0;overflow:auto}
.bar{display:flex;gap:10px}
.search{flex:1;display:flex;align-items:center;gap:10px;background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:0 14px;height:46px}
.search input{flex:1;background:none;border:0;outline:0;height:100%}
.bar .sel{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:0 12px;height:46px;min-width:170px}
.tg{display:flex;background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:3px}.tg button{width:50px;border:0;border-radius:6px;background:none;font-size:20px;color:var(--mut)}.tg .on{background:var(--ac);color:var(--ondark);box-shadow:0 0 0 1px #4ade8044,0 0 14px #22c55e33}
.lib{background:#0f1418;border:1px solid var(--line);border-radius:12px;padding:12px;flex:1;min-height:200px;overflow:auto}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(132px,1fr));gap:10px}
#catPager{margin-top:14px}
.pager{display:flex;flex-wrap:wrap;align-items:center;justify-content:center;gap:6px;background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:8px 10px}
.pgb{min-width:34px;height:32px;padding:0 9px;border:1px solid var(--line);border-radius:7px;background:var(--panel2);color:var(--tx);font-size:14px;font-weight:600;line-height:1}
.pgb:hover:not(:disabled){border-color:var(--ac2);color:var(--ac2)}
.pgb.on{background:var(--ac);border-color:var(--ac2);color:var(--ondark);box-shadow:0 0 0 1px #4ade8044,0 0 14px #22c55e44}
.pgb:disabled{opacity:.35;cursor:default}
.pgx{color:var(--mut);padding:0 2px}
.pggoto{margin-left:8px;color:var(--mut);font-size:13px;display:flex;align-items:center;gap:6px}
.pggoto input{width:64px;height:30px;padding:0 8px;background:var(--bg2);border:1px solid var(--line);border-radius:7px;color:var(--tx);text-align:center;font-size:14px}
.card{background:var(--panel);border:2px solid transparent;border-radius:8px;overflow:hidden;cursor:pointer;text-align:left;padding:0;display:flex;flex-direction:column;position:relative}
.card:hover{border-color:#3a4a55}.card.sel{border-color:var(--ac2);box-shadow:0 0 0 1px #22c55e66,0 0 18px #22c55e55}.card.sel .cap{background:#102a1b}
.cv{position:relative;aspect-ratio:3/3.2;display:flex;align-items:center;justify-content:center;text-align:center;padding:8px;font-weight:800;font-size:clamp(12px,1.1vw,17px);line-height:1.22;text-shadow:0 2px 6px #000,0 0 14px #000a;overflow-wrap:anywhere}
.cap{padding:7px 9px;font-size:13px;color:#dbe6ec;background:#101820;min-height:38px}.cap small{display:block;color:var(--mut);font-size:12px}
a.card{color:inherit;text-decoration:none}.heart{position:absolute;top:6px;right:6px;font-size:16px;color:var(--red);text-shadow:0 0 6px #000}
.cbtn{position:absolute;left:6px;bottom:6px;width:27px;height:27px;display:flex;align-items:center;justify-content:center;border-radius:6px;border:1px solid #ffffff40;background:#0b1216e6;color:#dbe6ec;font-size:14px;line-height:1;padding:0;z-index:2;opacity:.72;box-shadow:0 2px 8px #000a;transition:opacity .15s,border-color .15s,background .15s,color .15s}
.card:hover .cbtn,.card:focus-within .cbtn,.cbtn:focus-visible{opacity:1;border-color:var(--ac2)}
.cbtn:hover{border-color:var(--ac2);background:#102a1b;color:#7ef2a2}
.card.nocover .cbtn{opacity:.9;border-color:#67e8a355;background:#0b1216ee}
.card.nocover .cbtn:hover{background:#102a1b}
.cvprev{width:150px;aspect-ratio:3/4;border-radius:8px;background:#000 center/cover no-repeat;border:1px solid var(--line);display:flex;align-items:center;justify-content:center;color:var(--mut);font-size:12.5px;text-align:center;padding:8px}
.grid.list{grid-template-columns:1fr}.grid.list .card{flex-direction:row;align-items:center}.grid.list .cv{width:70px;aspect-ratio:1;font-size:13px;flex:none}.grid.list .cap{flex:1;min-height:0;display:flex;gap:20px;align-items:center}
.row3{display:grid;grid-template-columns:1.15fr 1fr .85fr;gap:12px;align-items:stretch}.row3>.box{height:100%;box-sizing:border-box}
.box{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:12px 14px}
.box h3{margin:0 0 10px;font-size:15px;font-weight:600;display:flex;align-items:center;gap:8px}.box h3 a{margin-left:auto;color:var(--ac2);font-size:13px;font-weight:400;cursor:pointer;text-decoration:underline}
.rec{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}
.rc{display:flex;background:var(--panel2);border:0;border-radius:6px;overflow:hidden;text-align:left;padding:0;height:78px}.rc:hover{outline:1px solid var(--ac2)}
.rc .th{width:78px;flex:none;display:flex;align-items:center;justify-content:center;font-size:11px;font-weight:800;text-align:center}.rc .tx{padding:8px 10px;font-size:13px}.rc .tx small{display:block;color:var(--mut);margin-top:4px}
.q{display:grid;grid-template-columns:auto minmax(70px,1fr);gap:8px 10px;align-items:center;font-size:12.5px}.q select{background:var(--panel2);border:1px solid var(--line);border-radius:6px;padding:6px 8px;width:100%;min-width:0}
.mon{display:flex;flex-direction:column;gap:9px;font-size:13px}.mon .r{display:flex;align-items:center;gap:12px}.meter{width:44px;height:14px;background:#0e2a1a;border-radius:2px;overflow:hidden;flex:none}.meter i{display:block;height:100%;background:var(--ok);transition:width .4s}.mon .v{color:var(--ok)}
.mst{font-size:12px;color:var(--mut);border-bottom:1px solid var(--line);padding-bottom:7px;word-break:break-all}
.spark{width:100%;height:34px}
.det{padding:12px 14px 12px 0;display:flex;flex-direction:column;gap:12px;min-height:0;overflow:auto}
.dp{background:var(--panel);border:1px solid var(--line);border-radius:12px;overflow:hidden;display:flex;flex-direction:column;gap:12px;padding-bottom:12px}
.dp .cv{aspect-ratio:16/8.4;font-size:clamp(18px,2vw,34px);border-radius:0;line-height:1.2}
.dp h2{margin:0;text-align:center;font-size:18px;font-weight:500}
.meta{padding:0 16px;display:grid;grid-template-columns:28px 90px 1fr;gap:9px 4px;align-items:center;font-size:14px}.meta span:nth-child(3n+2){color:#c8d3da}
.dp p{margin:0;padding:0 16px;color:#c2cdd4;font-size:14.5px;line-height:1.45}
.btns{padding:0 14px;display:flex;flex-direction:column;gap:8px}
.btn{height:42px;border-radius:6px;border:1px solid var(--line);background:var(--panel2);display:flex;align-items:center;justify-content:center;gap:10px}.btn:hover{border-color:var(--ac2)}
.btn.pri{background:var(--ac);border-color:var(--ac);color:var(--ondark);font-weight:700;font-size:16px;height:46px}.btn.pri:hover{background:var(--ac2)}
.view{padding:6px 4px}.view h2{margin:0 0 12px}.view .cardsx{display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:10px}
.view .box button{margin-top:8px}
.tbl{width:100%;border-collapse:collapse}.tbl td{padding:8px;border-bottom:1px solid var(--line)}.tbl kbd{background:var(--panel2);border:1px solid var(--line);border-radius:5px;padding:2px 8px}
.ov{position:absolute;inset:0;background:#000c;display:none;align-items:center;justify-content:center;z-index:100;flex-direction:column;gap:14px;text-align:center}.ov.on{display:flex}
.folder-picker{width:min(760px,92vw);max-height:min(680px,86vh);background:linear-gradient(180deg,#141a20,#0f1418);border:1px solid #33404a;border-radius:14px;box-shadow:0 24px 70px #000c,0 0 0 1px #ffffff08;display:flex;flex-direction:column;overflow:hidden;text-align:left}
.folder-head{height:54px;display:flex;align-items:center;gap:10px;padding:0 16px;border-bottom:1px solid var(--line);background:#10161b}
.folder-head .fi{color:var(--ac2);font-size:19px}.folder-head h2{margin:0;font-size:16px;font-weight:600}.folder-head .sp{flex:1}.folder-head button{width:32px;height:30px;border:0;border-radius:6px;background:transparent}.folder-head button:hover{background:#28323b}
.folder-nav{display:flex;align-items:center;gap:6px;padding:10px 12px;border-bottom:1px solid var(--line);background:#0c1115}
.folder-nav button{width:34px;height:32px;border:1px solid var(--line);border-radius:6px;background:var(--panel2);color:#dbe6ec}.folder-nav button:hover{border-color:var(--ac2)}
.folder-path{flex:1;min-width:0;height:32px;display:flex;align-items:center;padding:0 10px;background:#090d10;border:1px solid var(--line);border-radius:6px;color:#c9d5dc;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.folder-list{padding:10px;overflow:auto;min-height:180px;display:grid;grid-template-columns:repeat(auto-fill,minmax(190px,1fr));gap:6px;background:#0b1014}
.folder-item{display:flex;align-items:center;gap:10px;height:44px;padding:0 10px;border:1px solid transparent;border-radius:7px;background:#12191f;color:#dbe6ec;text-align:left}
.folder-item:hover{background:#1b252d;border-color:#34434e}.folder-item.sel{background:#102a1b;border-color:#4ade80;color:#eaffef}
.folder-item .folder-icon{font-size:19px}.folder-empty{grid-column:1/-1;display:flex;align-items:center;justify-content:center;color:var(--mut);min-height:140px}
.folder-foot{display:flex;align-items:center;gap:10px;padding:12px;border-top:1px solid var(--line);background:#0f1418}.folder-selected{flex:1;min-width:0;color:var(--mut);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.folder-selected b{color:#dbe6ec;font-weight:500}.folder-actions{display:flex;gap:8px}.folder-actions .btn{height:38px;padding:0 16px}
.screen{width:min(640px,86%);aspect-ratio:16/10;background:#000;border:3px solid #333;border-radius:10px;display:flex;align-items:center;justify-content:center;flex-direction:column;gap:8px;font-family:ui-monospace,Consolas,monospace;color:#7dffa0;box-shadow:0 0 40px #22c55e55}
.modal{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:20px 24px;max-width:460px;width:86%;text-align:left}.modal h2{margin-top:0}
.modal .mv{display:flex;gap:8px;margin-top:14px}
.frm{display:grid;grid-template-columns:104px 1fr;gap:8px 10px;align-items:center}
.frm label{color:var(--mut);font-size:13.5px;text-align:right}
.frm input,.frm textarea{background:var(--panel2);border:1px solid var(--line);border-radius:6px;padding:8px 10px;width:100%;font:inherit;color:var(--tx)}
.frm input:focus,.frm textarea:focus{border-color:var(--ac2);outline:none}
.frm textarea{resize:vertical;min-height:82px}
.frm .hint{grid-column:2;color:var(--mut);font-size:12.5px}
.dl{display:grid;grid-template-columns:88px 1fr;gap:6px 10px;font-size:14px}
.dl span:nth-child(odd){color:var(--mut)}
.dl b{font-weight:500;word-break:break-all}
.toast{position:absolute;left:50%;bottom:20px;transform:translateX(-50%);background:var(--ac);color:var(--ondark);font-weight:600;padding:10px 18px;border-radius:8px;opacity:0;pointer-events:none;transition:.25s;z-index:200}.toast.on{opacity:1}
@media(max-width:1150px){.body{grid-template-columns:200px 1fr}.det{display:none}.grid{grid-template-columns:repeat(3,1fr)}.row3{grid-template-columns:1fr}}
@media(max-width:700px){.body{grid-template-columns:1fr;grid-template-rows:auto 1fr}.side{flex-direction:row;overflow-x:auto;padding:6px}.brand,.pc,.hr{display:none}.nav{display:flex}.nav button{white-space:nowrap;width:auto}.grid{grid-template-columns:repeat(2,1fr)}.bar{flex-wrap:wrap}.rec{grid-template-columns:1fr}}
/* Save State: ranuras nativas NP2kai */
.state-view{display:flex;flex-direction:column;gap:14px}.state-head{display:flex;align-items:center;gap:12px;flex-wrap:wrap}.state-head p{color:var(--mut);margin:4px 0 0}.state-grid{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:10px}.state-slot{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:12px;min-width:0}.state-slot.occupied{border-color:#356b4a}.state-slot-top{display:flex;align-items:center;justify-content:space-between;margin-bottom:10px}.state-slot-top b{font-size:16px}.state-meta{color:var(--mut);font-size:11.5px;min-height:34px;word-break:break-word}.state-actions{display:flex;gap:6px;margin-top:10px}.state-actions .btn{height:34px;flex:1;font-size:12px;padding:0 6px}.state-actions .btn:disabled{opacity:.35;cursor:not-allowed}.state-note{color:var(--mut);font-size:12px;line-height:1.5}.state-refresh{margin-left:auto;padding:0 12px;height:36px}@media(max-width:900px){.state-grid{grid-template-columns:repeat(2,minmax(0,1fr))}}
/* Shader: estilos aislados con variables visuales existentes */
.shader-modal{width:min(620px,88vw);max-width:620px;max-height:82vh;overflow:auto;padding:0;background:var(--panel);border:1px solid var(--line);border-radius:12px;box-shadow:0 18px 60px #000b}.shader-head{display:flex;align-items:center;gap:10px;padding:14px 18px;border-bottom:1px solid var(--line);background:#090d10}.shader-head h2{font-size:17px;font-weight:600;margin:0}.shader-head .sh-sp{flex:1}.shader-head small{color:var(--mut)}.shader-body{display:grid;grid-template-columns:minmax(0,1fr) minmax(190px,.72fr);gap:10px;padding:10px}.shader-tabs{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:12px}.shader-tabs button{background:var(--panel2);border:1px solid var(--line);border-radius:6px;padding:7px 10px;color:var(--mut)}.shader-tabs button.on{background:var(--ac);border-color:var(--ac);color:var(--ondark);font-weight:600}.shader-group{background:#0f1418;border:1px solid var(--line);border-radius:10px;padding:12px;margin-bottom:10px}.shader-group h3{margin:0 0 12px;font-size:14px;font-weight:600}.shader-control{display:grid;grid-template-columns:132px minmax(80px,1fr) 44px;gap:10px;align-items:center;margin:10px 0;font-size:13px}.shader-control label{color:#c8d3da}.shader-control input[type=range]{width:100%;accent-color:var(--ac)}.shader-control output{color:var(--ac2);text-align:right;font-variant-numeric:tabular-nums}.shader-control select{grid-column:2/4;background:var(--panel2);border:1px solid var(--line);border-radius:6px;padding:7px;color:var(--tx)}.shader-toggle{display:flex;align-items:center;justify-content:space-between;padding:8px 0;border-bottom:1px solid #28323b;font-size:13px}.shader-toggle input{width:17px;height:17px;accent-color:var(--ac)}.shader-preview{position:static;align-self:start}.shader-screen{aspect-ratio:4/3;max-height:190px;border:3px solid #303a42;border-radius:9px;background:#050709;overflow:hidden;position:relative;box-shadow:0 0 30px #000a}.shader-art{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;display:block;filter:brightness(1) contrast(1)}.shader-art:before{content:"";position:absolute;inset:0;pointer-events:none;background:repeating-linear-gradient(to bottom,transparent 0 2px,#000 3px);opacity:var(--sh-scan,0)}.shader-art:after{content:"";position:absolute;inset:0;pointer-events:none;background:radial-gradient(ellipse at center,transparent 45%,#000 100%);opacity:var(--sh-vig,0)}.shader-rgb{position:absolute;inset:0;pointer-events:none;background:repeating-linear-gradient(90deg,#f44 0 1px,#4f4 1px 2px,#48f 2px 3px,transparent 3px 4px);mix-blend-mode:screen}.shader-glow{position:absolute;inset:0;pointer-events:none;box-shadow:inset 0 0 35px 8px #8cffb8}#shaderOv{background:transparent!important;pointer-events:none!important}#shaderOv .shader-modal{pointer-events:auto;position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);resize:both;min-width:430px;min-height:360px;overflow:auto}#shaderDrag{cursor:move;user-select:none}#shaderDrag button{cursor:pointer}.shader-art-overlay{position:absolute;inset:0;pointer-events:none;background:repeating-linear-gradient(to bottom,transparent 0 2px,rgba(0,0,0,.75) 3px 4px),radial-gradient(ellipse at center,transparent 42%,rgba(0,0,0,.9) 100%);opacity:var(--sh-scan,0);mix-blend-mode:multiply}.shader-preview-note{color:var(--mut);font-size:12px;margin:8px 2px 12px;line-height:1.45}.shader-actions{display:flex;gap:8px;flex-wrap:wrap;padding:0 14px 14px}.shader-actions .btn{padding:0 13px}.shader-status{font-size:12px;color:var(--mut);margin-left:auto;align-self:center}@media(max-width:760px){.shader-body{grid-template-columns:1fr}.shader-preview{position:static}.shader-control{grid-template-columns:112px minmax(70px,1fr) 38px}.shader-modal{max-height:94vh}}
/* Shader controls: preview layers correspond to the supported CRT effects */
.shader-vignette{position:absolute;inset:0;pointer-events:none;background:linear-gradient(90deg,#000 0%,transparent 28%,transparent 72%,#000 100%),linear-gradient(180deg,#000 0%,transparent 24%,transparent 76%,#000 100%);mix-blend-mode:multiply;opacity:0}
.shader-art-overlay{background:repeating-linear-gradient(to bottom,transparent 0 1px,rgba(0,0,0,.78) 1px 2px);mix-blend-mode:multiply;opacity:0}
.shader-rgb{background:repeating-linear-gradient(90deg,rgba(255,70,70,.9) 0 1px,rgba(70,255,90,.9) 1px 2px,rgba(75,110,255,.9) 2px 3px,transparent 3px 4px);mix-blend-mode:screen;opacity:0}
.shader-glow{box-shadow:inset 0 0 24px 5px rgba(190,225,255,.55),0 0 16px rgba(190,225,255,.25);opacity:0}
.shader-curve{position:absolute;inset:0;pointer-events:none;border-radius:10%/8%;box-shadow:inset 0 0 22px 2px rgba(0,0,0,.75),inset 0 0 3px 1px rgba(255,255,255,.18);opacity:0}
</style>
</head>
<body>
<div class="app" id="app">
  <div class="title"><span class="logo">🎮</span><b>NEC PC-98 Emulador</b><span>v1.0.0</span><span>—</span><b>Jugar</b><span>•</span><b>Explorar</b><span>•</span><b>Disfrutar</b><div class="sp"></div>
    <div class="wc"><button data-w="min">—</button><button data-w="max">☐</button><button class="x" data-w="close">✕</button></div></div>
  <div class="menubar" id="menubar"></div>
  <div class="body">
    <aside class="side">
      <div class="brand">NEC<br>PC-98<i></i></div>
      <nav class="nav" id="nav"></nav>
    </aside>
    <main class="main" id="main"></main>
    <aside class="det" id="det"></aside>
  </div>
  <div class="ov" id="ov"></div>
  <div class="ov" id="folderOv" style="z-index:130">
    <section class="folder-picker" role="dialog" aria-modal="true" aria-labelledby="folderTitle">
      <header class="folder-head">
        <span class="fi">📁</span><h2 id="folderTitle">Seleccionar carpeta de juegos</h2><span class="sp"></span>
        <button id="folderClose" title="Cerrar">✕</button>
      </header>
      <div class="folder-nav">
        <button id="folderBack" title="Atrás">←</button>
        <button id="folderUp" title="Subir un nivel">↑</button>
        <div class="folder-path" id="folderPath">Este equipo</div>
      </div>
      <div class="folder-list" id="folderList"></div>
      <footer class="folder-foot">
        <div class="folder-selected">Carpeta seleccionada: <b id="folderSelected">—</b></div>
        <div class="folder-actions">
          <button class="btn" id="folderCancel">Cancelar</button>
          <button class="btn pri" id="folderUse">✓ Usar carpeta</button>
        </div>
      </footer>
    </section>
  </div>
  <div class="toast" id="toast"></div>
<div class="ov" id="shaderOv" style="z-index:120;background:transparent;pointer-events:none"><section class="shader-modal" role="dialog" aria-modal="false" aria-labelledby="shaderTitle"><header class="shader-head" id="shaderDrag"><span style="color:var(--ac2);font-size:19px">▧</span><h2 id="shaderTitle">Shader · Filtro CRT</h2><small>Controles del shader CRT</small><span class="sh-sp"></span><button class="btn" id="shaderClose" style="height:30px;padding:0 10px">✕</button></header><div class="shader-body"><div><div class="shader-tabs" id="shaderTabs"><button class="on" data-shtab="general">General</button><button data-shtab="scan">Scanlines</button><button data-shtab="mask">RGB Mask</button><button data-shtab="finish">Vignette · Glow · Curvature</button></div><div class="shader-group" data-shpanel="general"><h3>Configuración general</h3><div class="shader-toggle"><span>Activar procesamiento CRT</span><input type="checkbox" id="sh-enabled" checked></div><div class="shader-control"><label for="sh-profile">Perfil activo</label><select id="sh-profile"><option value="global">Perfil general</option><option value="game">Perfil de este juego</option></select></div><p class="shader-preview-note">Los controles corresponden a los parámetros que existen en el shader CRT: intensidad de scanlines, máscara RGB, vignette, glow y curvatura. Cada efecto se puede activar o desactivar por separado.</p><p class="shader-preview-note">Brillo y contraste se ajustan desde Configuración Rápida y se procesan en el shader Direct3D. Los perfiles general y por juego también guardan esos valores.</p></div><div class="shader-group" data-shpanel="scan" hidden><h3>Líneas de barrido (Scanlines)</h3><div class="shader-toggle"><span>Activar Scanlines</span><input type="checkbox" id="sh-scanEnabled" checked></div><div class="shader-control"><label for="sh-scan">Intensidad</label><input id="sh-scan" type="range" min="0" max="100" step="1" value="28"><output id="sh-scan-v">28%</output></div><p class="shader-preview-note">Control real: ScanlineStrength (0.00–1.00). La separación de líneas se calcula según la resolución de salida.</p></div><div class="shader-group" data-shpanel="mask" hidden><h3>Máscara de fósforo RGB</h3><div class="shader-toggle"><span>Activar RGB Mask</span><input type="checkbox" id="sh-maskEnabled" checked></div><div class="shader-control"><label for="sh-mask">Intensidad</label><input id="sh-mask" type="range" min="0" max="100" step="1" value="12"><output id="sh-mask-v">12%</output></div><p class="shader-preview-note">Control real: EffectStrengths.x. El patrón disponible es Slot Mask, con triadas RGB fijas; el shader no expone selector de patrón ni tamaño.</p></div><div class="shader-group" data-shpanel="finish" hidden><h3>Vignette</h3><div class="shader-toggle"><span>Activar Vignette</span><input type="checkbox" id="sh-vignetteEnabled" checked></div><div class="shader-control"><label for="sh-vignette">Intensidad</label><input id="sh-vignette" type="range" min="0" max="100" step="1" value="18"><output id="sh-vignette-v">18%</output></div><p class="shader-preview-note">Control real: EffectStrengths.y. Oscurece gradualmente los bordes, manteniendo el centro.</p><div style="height:1px;background:var(--line);margin:12px 0"></div><h3>Glow / Bloom</h3><div class="shader-toggle"><span>Activar Glow</span><input type="checkbox" id="sh-glowEnabled" checked></div><div class="shader-control"><label for="sh-glow">Intensidad</label><input id="sh-glow" type="range" min="0" max="100" step="1" value="10"><output id="sh-glow-v">10%</output></div><p class="shader-preview-note">Control real: EffectStrengths.w. Genera halo a partir de píxeles luminosos cercanos.</p><div style="height:1px;background:var(--line);margin:12px 0"></div><h3>Curvatura de pantalla</h3><div class="shader-toggle"><span>Activar Curvature</span><input type="checkbox" id="sh-curvatureEnabled"></div><div class="shader-control"><label for="sh-curvature">Intensidad</label><input id="sh-curvature" type="range" min="0" max="100" step="1" value="0"><output id="sh-curvature-v">0%</output></div><p class="shader-preview-note">Control real: EffectStrengths.z, escalado internamente hasta 0.04.</p></div></div><aside class="shader-preview"><div class="box" style="padding:10px"><h3 style="margin:0 0 10px;font-size:14px">Vista previa de referencia</h3><div class="shader-screen"><img class="shader-art" id="shaderArt" alt="Imagen de muestra para previsualizar los efectos CRT"><div class="shader-art-overlay" id="shaderScanlines" aria-hidden="true"></div><div class="shader-vignette" id="shaderVignette" aria-hidden="true"></div><div class="shader-rgb" id="shaderRgb" aria-hidden="true"></div><div class="shader-glow" id="shaderGlow" aria-hidden="true"></div><div class="shader-curve" id="shaderCurve" aria-hidden="true"></div></div><div class="shader-preview-note">Muestra visual orientativa. Los cambios se envían en tiempo real al renderizador NP2kai cuando el emulador se inicia desde este lanzador.</div><label class="btn" for="shaderImageFile" style="height:32px;padding:0 9px;font-size:12px">Cambiar imagen de muestra…</label><input id="shaderImageFile" type="file" accept="image/png,image/jpeg,image/webp" hidden></div><div class="shader-group"><h3>Perfiles</h3><div style="display:flex;gap:7px;flex-wrap:wrap"><button class="btn" id="shaderExport">⇩ Exportar JSON</button><button class="btn" id="shaderImport">⇧ Importar JSON</button><input type="file" id="shaderFile" accept="application/json,.json" hidden></div></div></aside></div><footer class="shader-actions"><button class="btn pri" id="shaderSave">Guardar perfil</button><button class="btn" id="shaderReset">Restablecer</button><button class="btn" id="shaderClose2">Cerrar</button><span class="shader-status" id="shaderStatus">Perfil local · aplicación en NP2kai pendiente</span></footer></section></div>
</div>
<script>
const DEMO=[
{id:1,n:"Doukyuusei 2",t:"同級生2",g:"Novela Visual",m:"PC-9821",s:5.3,p:12,fav:1,c:"linear-gradient(160deg,#5b3bd6,#a6b9ff 55%,#f3c9d6)",d:"Una conmovedora historia de amor ambientada en el instituto, con múltiples finales y personajes inolvidables."},
{id:2,n:"Tokimeki Memorial",t:"ときめきメモリアル",g:"Simulación",m:"PC-9821",s:7.1,p:8,fav:0,c:"linear-gradient(160deg,#c0583a,#f3b86b 50%,#e86fa8)",d:"Simulador de vida escolar: estudia, practica deportes y conquista a la chica de tus sueños antes de la graduación."},
{id:3,n:"Star Blazers",t:"STAR BLAZERS",g:"Shooter",m:"PC-9801",s:2.4,p:3,fav:0,c:"linear-gradient(160deg,#050816,#1a2a66 60%,#d4481a)",d:"Shooter espacial de acción frenética a bordo de una gran nave de guerra."},
{id:4,n:"Sotsugyou",t:"卒業",g:"Simulación",m:"PC-9801",s:3.8,p:5,fav:0,c:"linear-gradient(160deg,#3ca35a,#b7e08a 60%,#7ab7ff)",d:"Guía a cinco estudiantes hasta su graduación en este clásico simulador de crianza."},
{id:5,n:"1941 Counter Attack",t:"1941",g:"Shooter",m:"PC-9801",s:1.2,p:2,fav:0,c:"linear-gradient(160deg,#2f6fd0,#e0a73a 60%,#c0412a)",d:"Arcade de aviones de la Segunda Guerra Mundial con jefes enormes y mucha potencia de fuego."},
{id:6,n:"Rance Quest",t:"Rance Quest",g:"RPG",m:"PC-9821",s:9.6,p:6,fav:0,c:"linear-gradient(160deg,#4e8b4a,#f2cf6b 50%,#46a7d8)",d:"Aventura de rol con el infame Rance, combates por turnos y un humor muy particular."},
{id:7,n:"Muv-Luv",t:"マブラヴ",g:"Novela Visual",m:"PC-9821",s:12.4,p:4,fav:0,c:"linear-gradient(160deg,#1c1860,#5a4be0 55%,#8a9bff)",d:"Drama romántico que da un giro inesperado hacia la ciencia ficción y los mechas."},
{id:8,n:"風の伝説ザナドゥ Xanadu",t:"風の伝説ザナドゥ",g:"RPG",m:"PC-9801",s:4.9,p:7,fav:0,c:"linear-gradient(160deg,#1b3a7a,#6ea0e0 50%,#c8b27a)",d:"Segunda entrega de la saga Xanadu, con ciudades vivas y exploración libre."},
{id:9,n:"プリンセスメーカー Princess Maker",t:"プリンセスメーカー",g:"Simulación",m:"PC-9821",s:6.2,p:9,fav:0,c:"linear-gradient(160deg,#f2a58a,#ffe0cc 55%,#f08aa6)",d:"Cría a una niña durante ocho años y decide si será princesa, guerrera o algo más."},
{id:10,n:"ザナドゥ Xanadu",t:"ザナドゥ",g:"RPG",m:"PC-9801",s:2.9,p:10,fav:0,c:"linear-gradient(160deg,#1a1408,#6b4a18 55%,#d9a441)",d:"El RPG de acción que lo empezó todo, con mazmorras laberínticas y progresión por niveles."}];
let G=DEMO,API=false,FOLDER="",PENDING_FOLDER="";
const cs=g=>g.img?`background:#000 url('${g.img}') center/cover`:`background:${g.c}`;
let recents=[2,1,3],recents_ts={},sel=1,view="Biblioteca",mode="grid",q="",gen="",mod="";
const $=s=>document.querySelector(s),gm=i=>G.find(x=>x.id===i);
const esc=s=>String(s==null?"":s).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const SHADER_DEFAULTS={enabled:true,scanEnabled:true,scan:28,maskEnabled:true,mask:12,vignetteEnabled:true,vignette:18,glowEnabled:true,glow:10,curvatureEnabled:false,curvature:0,brightness:100,contrast:100};let shaderProfiles={global:{...SHADER_DEFAULTS},games:{}},shaderTab="general";const shaderIds=["enabled","scanEnabled","scan","maskEnabled","mask","vignetteEnabled","vignette","glowEnabled","glow","curvatureEnabled","curvature","brightness","contrast"];let shaderDraft={...SHADER_DEFAULTS};
function shaderReadControls(){const p={},base=shaderProfiles.games[String(sel||"")]||shaderProfiles.global||SHADER_DEFAULTS;for(const k of shaderIds){const e=$("#sh-"+k);if(e)p[k]=e.type==="checkbox"?e.checked:e.type==="range"?Number(e.value):e.value;else if(k==="brightness"||k==="contrast")p[k]=shaderDraft[k]??base[k]??100}return p}
function shaderWriteControls(p,applyLive=true){const v={...SHADER_DEFAULTS,...(p||{})};shaderDraft={...v};for(const k of shaderIds){const e=$("#sh-"+k);if(e){if(e.type==="checkbox")e.checked=!!v[k];else e.value=v[k]}}shaderPreview();if(applyLive)shaderApplyLive()}
function shaderPreview(){const p=shaderReadControls(),art=$("#shaderArt"),rgb=$("#shaderRgb"),glow=$("#shaderGlow"),scan=$("#shaderScanlines"),vignette=$("#shaderVignette"),curve=$("#shaderCurve");if(!art)return;const on=!!p.enabled;const stage=art.parentElement;stage.style.setProperty("--sh-scan",on&&p.scanEnabled?p.scan/100:0);stage.style.setProperty("--sh-vig",on&&p.vignetteEnabled?p.vignette/100:0);stage.style.setProperty("--sh-mask",on&&p.maskEnabled?p.mask/100:0);stage.style.setProperty("--sh-glow",on&&p.glowEnabled?p.glow/100:0);stage.style.setProperty("--sh-curve",on&&p.curvatureEnabled?p.curvature/100:0);if(scan)scan.style.opacity=on&&p.scanEnabled?p.scan/100:0;if(vignette)vignette.style.opacity=on&&p.vignetteEnabled?p.vignette/100:0;if(rgb)rgb.style.opacity=on&&p.maskEnabled?p.mask/100:0;if(glow)glow.style.opacity=on&&p.glowEnabled?p.glow/100:0;if(curve)curve.style.opacity=on&&p.curvatureEnabled?p.curvature/100:0;const map={scan:"%",mask:"%",vignette:"%",glow:"%",curvature:"%",brightness:"%",contrast:"%"};for(const [k,suffix] of Object.entries(map)){const out=$("#sh-"+k+"-v");if(out)out.textContent=p[k]+suffix}art.style.filter="brightness("+(p.brightness/100)+") contrast("+(p.contrast/100)+")"}
function shaderOpen(){const o=$("#shaderOv");o.classList.add("on");const gid=String(sel||"");const g=shaderProfiles.games[gid];$("#sh-profile").value=g?"game":"global";shaderWriteControls(g||shaderProfiles.global||SHADER_DEFAULTS);shaderStatus()}
let shaderApplyTimer=null;function shaderStatus(){const e=$("#shaderStatus");if(e)e.textContent=API?"NP2kai conectado · cambios CRT en tiempo real":"Vista previa local · inicia el puente para conectar NP2kai"}function shaderApplyLive(){if(!API)return;clearTimeout(shaderApplyTimer);shaderApplyTimer=setTimeout(()=>{jpost("/api/shader/apply",{id:String(sel||""),profile:shaderReadControls()}).then(r=>{if(!r.ok)throw Error(r.error||"No se pudo aplicar CRT");const e=$("#shaderStatus");if(e)e.textContent=r.applied?"Aplicado en NP2kai · tiempo real":(r.message||"Esperando a NP2kai")}).catch(err=>{const e=$("#shaderStatus");if(e)e.textContent="Error CRT · "+err.message})},90)}
function shaderSave(){const scope=$("#sh-profile").value,gid=String(sel||"");const profile=shaderReadControls();if(scope==="game"&&!gid){toast("Selecciona un juego para guardar su perfil");return}const payload={scope,id:gid,profile};if(API){jpost("/api/shader",payload).then(r=>{if(!r.ok)throw Error(r.error||"No se pudo guardar");if(scope==="game")shaderProfiles.games[gid]={...profile};else shaderProfiles.global={...profile};toast(scope==="game"?"Perfil Shader del juego guardado":"Perfil Shader general guardado")}).catch(e=>toast(e.message))}else{if(scope==="game")shaderProfiles.games[gid]={...profile};else shaderProfiles.global={...profile};toast("Perfil guardado en esta sesión; inicia el puente para persistirlo")}}
function shaderReset(){shaderWriteControls(SHADER_DEFAULTS);toast("Valores predeterminados restaurados")}
function shaderDownload(){const data={format:"pc98-shader-profile",version:1,profile:shaderReadControls()};const blob=new Blob([JSON.stringify(data,null,2)],{type:"application/json"});const url=URL.createObjectURL(blob);const a=document.createElement("a");a.href=url;a.download="pc98-shader-profile.json";a.click();URL.revokeObjectURL(url)}
function shaderImportFile(file){if(!file)return;const rd=new FileReader();rd.onload=()=>{try{const d=JSON.parse(rd.result),raw=d&&typeof d==="object"&&!Array.isArray(d)?(d.profile||d):null;if(!raw||typeof raw!=="object"||Array.isArray(raw))throw Error("El perfil JSON no contiene un objeto válido");if(d.format&&d.format!=="pc98-shader-profile")throw Error("Formato de perfil no compatible");const p={...SHADER_DEFAULTS,...raw},scope=$("#sh-profile").value,gid=String(sel||"");if(scope==="game"&&!gid){toast("Selecciona un juego para importar su perfil");return}if(scope==="game")shaderProfiles.games[gid]={...p};else shaderProfiles.global={...p};shaderWriteControls(p,false);if(API){jpost("/api/shader",{scope,id:gid,profile:p}).then(r=>{if(!r.ok)throw Error(r.error||"No se pudo guardar el perfil importado");toast(scope==="game"?"Perfil del juego importado y guardado":"Perfil general importado y guardado")}).catch(err=>toast("Perfil cargado, pero no se pudo guardar: "+err.message))}else toast("Perfil importado en esta sesión; inicia el puente para guardarlo") }catch(err){toast(err.message||"El archivo JSON no es válido")}};rd.readAsText(file)}
function shaderControlChanged(e){const el=e.target;if(!el||!el.id||!el.id.startsWith("sh-"))return;const key=el.id.slice(3);if(key==="brightness"||key==="contrast")shaderDraft[key]=Math.max(0,Math.min(200,Number(el.value)||0));shaderPreview();shaderApplyLive()}document.addEventListener("input",shaderControlChanged);document.addEventListener("change",shaderControlChanged);
$("#shaderClose").onclick=$("#shaderClose2").onclick=()=>$("#shaderOv").classList.remove("on");
const shDrag=$("#shaderDrag"),shModal=$("#shaderOv .shader-modal");let shMove=null;
if(shDrag&&shModal){shDrag.addEventListener("pointerdown",e=>{if(e.target.closest("button"))return;const r=shModal.getBoundingClientRect();shMove={x:e.clientX-r.left,y:e.clientY-r.top};shDrag.setPointerCapture(e.pointerId)});shDrag.addEventListener("pointermove",e=>{if(!shMove)return;const x=Math.max(0,Math.min(innerWidth-shModal.offsetWidth,e.clientX-shMove.x));const y=Math.max(0,Math.min(innerHeight-shModal.offsetHeight,e.clientY-shMove.y));shModal.style.left=x+"px";shModal.style.top=y+"px";shModal.style.transform="none"});shDrag.addEventListener("pointerup",()=>shMove=null);shDrag.addEventListener("pointercancel",()=>shMove=null)}
const shImage=$("#shaderImageFile"),shArt=$("#shaderArt");
const shDefault='data:image/svg+xml;charset=utf-8,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 480"><defs><linearGradient id="g" x2="0" y2="1"><stop stop-color="#203c55"/><stop offset="1" stop-color="#080e19"/></linearGradient></defs><rect width="640" height="480" fill="url(#g)"/><path d="M0 330L150 210 260 300 390 150 640 330V480H0Z" fill="#172c35"/><circle cx="490" cy="105" r="48" fill="#b7a3ff" opacity=".8"/><rect x="42" y="42" width="556" height="396" fill="none" stroke="#7fe6b0" stroke-width="3"/><text x="62" y="90" fill="#e8f5ef" font-family="monospace" font-size="25">NEC PC-98 / GAME PREVIEW</text><text x="62" y="390" fill="#9de7c1" font-family="monospace" font-size="19">640 × 400 · RGB DISPLAY</text></svg>');
if(shArt)shArt.src=shDefault;
if(shImage)shImage.onchange=e=>{const file=e.target.files&&e.target.files[0];if(!file)return;if(!/^image\/(png|jpeg|webp)$/.test(file.type))return toast("Formato de imagen no compatible");const rd=new FileReader();rd.onload=()=>{shArt.src=rd.result;toast("Imagen de vista previa actualizada")};rd.readAsDataURL(file)};
$("#shaderSave").onclick=shaderSave;$("#shaderReset").onclick=shaderReset;$("#shaderExport").onclick=shaderDownload;$("#shaderImport").onclick=()=>$("#shaderFile").click();$("#shaderFile").onchange=e=>shaderImportFile(e.target.files[0]);
$("#shaderTabs").onclick=e=>{const b=e.target.closest("[data-shtab]");if(!b)return;shaderTab=b.dataset.shtab;document.querySelectorAll("[data-shtab]").forEach(x=>x.classList.toggle("on",x===b));document.querySelectorAll("[data-shpanel]").forEach(x=>x.hidden=x.dataset.shpanel!==shaderTab)};
$("#sh-profile").onchange=()=>{const gid=String(sel||"");shaderWriteControls($("#sh-profile").value==="game"?(shaderProfiles.games[gid]||SHADER_DEFAULTS):shaderProfiles.global)};
function shaderLoadProfiles(){if(!API)return;fetch("/api/shader?id="+encodeURIComponent(String(sel||""))).then(r=>r.json()).then(j=>{if(j.ok){shaderProfiles=j.profiles||shaderProfiles;const active=j.active||shaderProfiles.games[String(sel||"")]||shaderProfiles.global||SHADER_DEFAULTS;shaderWriteControls(active)}}).catch(()=>{})}

const NAV=[["🏠","Biblioteca"],["♥","Favoritos"],["🕒","Recientes"],["▣","Save State"],["☰","Listas"],["🧭","Explorar"],["🛍","Tienda / Extras"],"-",["⚙","Configuración"],["🎮","Controles"],["ℹ","Acerca de"]];
$("#nav").innerHTML=NAV.map(n=>n==="-"?'<div class="hr"></div>':`<button data-v="${n[1]}"><span class="ic">${n[0]}</span>${n[1]}</button>`).join("");
const MENUS={Archivo:["Abrir imagen de disco…","Añadir carpeta de juegos","Salir"],Juego:["Iniciar juego","Añadir a favoritos","Carátula…","Editar datos","Ver detalles"],"Configuración":["Preferencias","Controles","Shader…"],Ayuda:["Acerca de","Atajos de teclado"]};
$("#menubar").innerHTML=Object.entries(MENUS).map(([k,v])=>`<div class="mi"><button>${k}</button><div class="dd">${v.map(x=>`<button data-m="${x}">${x}</button>`).join("")}</div></div>`).join("");
function toast(t){const e=$("#toast");e.textContent=t;e.classList.add("on");clearTimeout(toast.h);toast.h=setTimeout(()=>e.classList.remove("on"),1800)}
function card(g){return`<div class="card ${g.id===sel?"sel":""}${g.img?"":" nocover"}" data-id="${g.id}" role="button" tabindex="0" aria-label="${esc(g.n)}"><div class="cv" style="${cs(g)}">${g.img?"":g.t}<button class="cbtn" data-cover="${g.id}" title="Poner o cambiar la carátula" aria-label="Poner o cambiar la carátula">🖼</button></div><div class="cap">${g.n}${mode==="list"?`<small>${g.g}</small><small>${g.m}</small><small>${g.s} MB</small>`:""}</div>${g.fav?'<span class="heart">♥</span>':""}</div>`}
function filtered(){return G.filter(g=>(!q||g.n.toLowerCase().includes(q)||g.t.includes(q))&&(!gen||g.g===gen)&&(!mod||g.m===mod))}
const CFG={res:["320 × 200","480 × 300","640 × 400","800 × 500","960 × 600","1280 × 800","1920 × 1200","2560 × 1600"],fil:["Ninguno","Scanlines"],fs:["Automático","Desactivado","1","2","3"]};
const RESOLUTION_LABELS={"×4":"320 × 200","×6":"480 × 300","×8":"640 × 400","×10":"800 × 500","×12":"960 × 600","×16":"1280 × 800","×24":"1920 × 1200","×32":"2560 × 1600"};
const sl=(a,v)=>a.map(x=>`<option${x===v?" selected":""}>${x}</option>`).join("");
const S={res:"640 × 400",fil:CFG.fil[0],aud:true,fs:CFG.fs[0]};
function hace(ts){const s=Math.max(0,Math.floor(Date.now()/1000-ts));if(s<60)return "ahora mismo";if(s<3600)return "hace "+Math.floor(s/60)+" min";if(s<86400)return "hace "+Math.floor(s/3600)+" h";const d=Math.floor(s/86400);return "hace "+d+(d===1?" día":" días")}
function recHTML(){return recents.filter(gm).slice(0,3).map(i=>{const g=gm(i),ts=recents_ts[i],w=ts?hace(ts):["3 h atras","1 dia atras","2 dias atras"][recents.indexOf(i)]||"hace poco";return`<button class="rc" data-id="${i}"><div class="th" style="${cs(g)}">${g.img?"":g.t.slice(0,6)}</div><div class="tx">${g.n}<small>(${w})</small></div></button>`}).join("")}
function initAudioControls(){
 const btn=$("#audioMute"),range=$("#audioVolume"),value=$("#audioVolumeValue"),status=$("#audioStatus"),down=$("#audioDown"),up=$("#audioUp");
 if(!btn||!range||!value||!status)return;
 let currentMuted=false,available=false;
 const show=d=>{
  if(d.ok){available=true;currentMuted=!!d.muted;range.value=d.volume;value.textContent=d.volume+"%";btn.textContent=currentMuted?"Activar sonido":"Silenciar";btn.disabled=false;range.disabled=false;status.textContent="NP2kai activo · sesión de audio controlada por proceso";}
  else{available=false;btn.disabled=true;range.disabled=true;status.textContent=d.error||"Control de audio no disponible";btn.textContent="No disponible";}
 };
 const refresh=()=>fetch("/api/audio").then(r=>r.json()).then(show).catch(()=>{available=false;btn.disabled=true;range.disabled=true;status.textContent="No se pudo consultar el audio de NP2kai";});
 let pending=null;
 const set=payload=>{if(pending)clearTimeout(pending);pending=setTimeout(()=>jpost("/api/audio",payload).then(d=>{if(!d.ok)throw Error(d.error||"No se pudo cambiar el audio");show(d)}).catch(e=>{status.textContent=e.message;available=false;btn.disabled=true;range.disabled=true}),100)};
 range.oninput=()=>{value.textContent=range.value+"%";if(available)set({volume:Number(range.value)})};
 const step=n=>{if(!available)return;const v=Math.max(0,Math.min(100,Number(range.value)+n));range.value=v;value.textContent=v+"%";set({volume:v})};
 if(down)down.onclick=()=>step(-5);if(up)up.onclick=()=>step(5);
 btn.onclick=()=>{if(available)set({muted:!currentMuted})};
 refresh();
}

function renderMain(){
 shaderDraft=shaderReadControls();
 const m=$("#main");
 if(view==="Biblioteca"||view==="Favoritos"){
  let list=filtered();if(view==="Favoritos")list=list.filter(g=>g.fav);
  const gens=[...new Set(G.map(g=>g.g))],mods=[...new Set(G.map(g=>g.m))];
  m.innerHTML=`<div class="bar"><label class="search">🔍<input id="q" placeholder="Buscar juegos..." value="${q}"></label>
  <select class="sel" id="gen"><option value="">Todos los géneros</option>${gens.map(x=>`<option${x===gen?" selected":""}>${x}</option>`).join("")}</select>
  <select class="sel" id="mod"><option value="">Todos los modelos</option>${mods.map(x=>`<option${x===mod?" selected":""}>${x}</option>`).join("")}</select>
  <div class="tg"><button data-mode="grid" class="${mode==="grid"?"on":""}" title="Cuadrícula">▦</button><button data-mode="list" class="${mode==="list"?"on":""}" title="Lista">☰</button></div></div>
  <div class="lib"><div class="grid ${mode}">${list.map(card).join("")||'<p style="color:var(--mut)">No hay discos en '+(FOLDER||"la carpeta de juegos")+'. Abre <b>⚙ Configuración → Elegir carpeta…</b>.</p>'}</div></div>${bottom()}`;
  initAudioControls();bindQ();
  const i=$("#q");i.oninput=()=>{q=i.value.toLowerCase();const p=i.selectionStart;renderMain();const n=$("#q");n.focus();n.setSelectionRange(p,p)};
  $("#gen").onchange=e=>{gen=e.target.value;renderMain()};$("#mod").onchange=e=>{mod=e.target.value;renderMain()};
 } else if(view==="Save State"){
  m.innerHTML=`<div class="state-view"><div class="box"><div class="state-head"><div><h2 style="margin:0">▣ Save State · NP2kai</h2><p>10 ranuras nativas del emulador. Las operaciones se envían directamente a NP2kai.</p></div><button class="btn state-refresh" id="stateRefresh">↻ Actualizar</button></div><p class="state-note" id="stateStatus">Consultando estado del emulador…</p></div><div class="state-grid" id="stateGrid"></div><div class="box state-note">Los estados nativos se guardan junto al ejecutable de NP2kai con extensión .S00 a .S09. Guardar en una ranura ocupada pedirá confirmación. Cargar reemplaza el estado actual.</div></div>`;
  stateRefresh();
 } else if(view==="Recientes"){
  m.innerHTML=`<div class="view"><h2>🕒 Recientes</h2><div class="cardsx">${recents.filter(gm).map(i=>card(gm(i))).join("")}</div></div>${bottom()}`;initAudioControls();bindQ();
 } else if(view==="Listas"){
  const gs=[...new Set(G.map(g=>g.g))];
  m.innerHTML=`<div class="view"><h2>☰ Listas</h2><div class="cardsx">${gs.map(x=>`<div class="box"><h3>${x}</h3>${G.filter(g=>g.g===x).map(g=>`<div>• ${g.n}</div>`).join("")}<button class="btn" data-lgen="${x}" style="width:100%">Ver en biblioteca</button></div>`).join("")}</div></div>`;
 } else if(view==="Explorar"){
  m.innerHTML=`<div class="view"><h2>🧭 Explorar</h2><div class="bar" style="margin-bottom:10px"><div class="tg">${[["myabandonware","MyAbandonware"],["romsfun","ROMsFun"]].map(s=>`<button data-site="${s[0]}" class="${site===s[0]?"on":""}" style="width:auto;padding:0 16px;font-size:14px">${s[1]}</button>`).join("")}</div><button class="btn" id="opensite" style="padding:0 16px">↗ Abrir sitio</button><button class="btn" id="imp" style="padding:0 16px">⬆ Importar disco o .zip</button><input type="file" id="impf" hidden multiple accept=".zip,.hdi,.nhd,.thd,.fdi,.d88,.88d,.hdm,.nfd,.xdf,.dup,.tfd,.d98,.98d,.hdd,.fdd"></div><div class="box" id="dz" style="margin-bottom:10px;color:var(--mut)">Haz clic en una portada para abrir la página del juego. Descarga allí lo que quieras y arrastra aquí el archivo (.zip o disco): se guarda en tu carpeta de juegos. Si lo descargas en tu carpeta de Descargas, se importa solo y le busca la carátula.</div><div class="grid" id="cat"><p style="color:var(--mut)">Cargando…</p></div><div id="catPager"></div></div>`;
  document.querySelectorAll("[data-site]").forEach(b=>b.onclick=()=>{site=b.dataset.site;catPage=1;renderMain()});
  $("#opensite").onclick=()=>window.open(SITEURL[site],"_blank","noopener");
  $("#imp").onclick=()=>API?$("#impf").click():toast("Requiere el puente");$("#impf").onchange=e=>importFiles(e.target.files);
  const dz=$("#dz");dz.ondragover=e=>e.preventDefault();dz.ondrop=e=>{e.preventDefault();API?importFiles(e.dataTransfer.files):toast("Requiere el puente")};
  loadCat();
 } else if(view==="Tienda / Extras"){
  const X=[["Pack de parches de traducción","Parches fan en español","Instalar"],["Fuentes japonesas JIS","Mejora la lectura de texto","Instalar"],["Filtro CRT Retro","Shader de tubo catódico","Instalar"],["BIOS alternativa","Compatibilidad extra","Instalar"]];
  m.innerHTML=`<div class="view"><h2>🛍 Tienda / Extras</h2><div class="cardsx">${X.map(x=>`<div class="box"><h3>${x[0]}</h3><div style="color:var(--mut)">${x[1]}</div><button class="btn" data-ex="${x[0]}" style="width:100%">${x[2]}</button></div>`).join("")}</div></div>`;
 } else if(view==="Configuración"){
  PENDING_FOLDER=FOLDER;
  m.innerHTML=`<div class="view"><h2>⚙ Configuración</h2><div class="box"><h3>📁 Carpeta de juegos</h3><div id="fold" style="color:var(--mut);margin-bottom:8px;word-break:break-all">${FOLDER||"(sin definir)"}</div><div style="display:flex;gap:8px"><button class="btn" id="fsel" style="flex:1">📂 Seleccionar carpeta…</button><button class="btn pri" id="fuse" style="flex:0 0 auto;padding:0 20px">Usar</button></div><div style="color:var(--mut);font-size:12.5px;margin-top:8px">Selecciona primero una carpeta y pulsa «Usar» para aplicarla. Los discos compatibles de esa carpeta y sus subcarpetas aparecerán en la biblioteca.</div></div><div class="box" style="margin-top:12px"><h3>🎛 Emulador</h3><div class="q" style="font-size:14px">${qc()}</div><div style="color:var(--mut);font-size:12.5px;margin-top:8px">Al lanzar se escriben en np21.ini: SampleHz, SkpFrame/DispSync y skipline. La resolución usa los multiplicadores nativos de NP2kai y conserva la proporción de pantalla.</div></div><div class="box" style="margin-top:12px"><h3>🔊 Audio · Solo NP2kai</h3><div style="display:flex;align-items:center;gap:10px;flex-wrap:wrap"><button class="btn" id="audioMute" style="padding:0 14px">Cargando…</button><label for="audioVolume" style="color:var(--mut)">Volumen</label><button class="btn" id="audioDown" title="Bajar 5%" style="width:34px">−</button><input id="audioVolume" type="range" min="0" max="100" value="100" style="flex:1;min-width:100px;accent-color:var(--ac)"><button class="btn" id="audioUp" title="Subir 5%" style="width:34px">+</button><output id="audioVolumeValue" style="min-width:42px;text-align:right">100%</output></div><div id="audioStatus" style="color:var(--mut);font-size:12.5px;margin-top:8px">Consultando la sesión de audio de NP2kai…</div><div style="color:var(--mut);font-size:12px;margin-top:5px">No modifica el volumen maestro de Windows ni el de otras aplicaciones.</div></div><div class="box" style="margin-top:12px"><h3>🎯 Perfil por juego</h3><div style="color:var(--mut);margin-bottom:8px">Los ajustes de arriba valen para todos. Guarda una excepción para el juego seleccionado.</div><div style="display:flex;gap:8px"><button class="btn" id="psave" style="flex:1">Guardar para este juego</button><button class="btn" id="pclear" style="flex:0 0 auto;padding:0 14px">Quitar</button></div><div id="pst" style="color:var(--mut);font-size:12.5px;margin-top:8px"></div></div><div class="box" style="margin-top:12px"><h3>🖼 Carátulas</h3><div id="cvst" style="color:var(--mut);margin-bottom:8px">Busca carátulas en internet para los juegos que no tengan una.</div><button class="btn" id="cvall" style="padding:0 18px">Buscar carátulas de todos</button></div></div>`;bindQ();$("#cvall").onclick=coverAll;pollCover();
  initAudioControls();
  $("#fsel").onclick=folderPickerOpen;
  $("#folderClose").onclick=folderPickerClose;
  $("#folderCancel").onclick=folderPickerClose;
  $("#folderBack").onclick=folderPickerBack;
  $("#folderUp").onclick=folderPickerUp;
  $("#folderUse").onclick=folderPickerUse;
  $("#fuse").onclick=()=>{const p=PENDING_FOLDER||FOLDER;if(!p)return toast("Selecciona primero una carpeta");const b=$("#fuse");if(b)b.disabled=true;jpost("/api/folder",{path:p}).then(r=>{if(!r.ok)throw Error(r.error||"No se pudo usar la carpeta");FOLDER=r.carpeta;PENDING_FOLDER="";toast("Biblioteca actualizada: "+r.juegos+" juego(s)");return reload()}).then(n=>{view="Biblioteca";renderAll();if(!n)toast("No se encontraron discos compatibles en esa carpeta")}).catch(e=>toast(e.message||"No se pudo actualizar la biblioteca")).finally(()=>{if(b)b.disabled=false})};
  $("#psave").onclick=()=>{const g=gm(sel);if(!g)return toast("Selecciona un juego");jpost("/api/perfil",{id:g.id,cfg:S}).then(()=>{const e=$("#pst");if(e)e.textContent="Perfil guardado para «"+g.n+"»";toast("Perfil del juego guardado")})};
  $("#pclear").onclick=()=>{const g=gm(sel);if(!g)return toast("Selecciona un juego");jpost("/api/perfil",{id:g.id,cfg:null}).then(()=>{const e=$("#pst");if(e)e.textContent="«"+g.n+"» usa el perfil general";toast("Perfil del juego quitado")})};
 } else if(view==="Controles"){
  const K=[["Mover","↑ ↓ ← →"],["Aceptar / Disparo","Z"],["Cancelar","X"],["Menú","Esc"],["Pausa","P"],["Pantalla completa","F11"],["Captura","F12"]];
  m.innerHTML=`<div class="view"><h2>🎮 Controles</h2><div class="box"><table class="tbl">${K.map(k=>`<tr><td>${k[0]}</td><td><kbd>${k[1]}</kbd></td></tr>`).join("")}</table></div></div>`;
 } else {
  m.innerHTML=`<div class="view"><h2>ℹ Acerca de</h2><div class="box"><b>NEC PC-98 Emulador</b> v1.0.0<br><span style="color:var(--mut)">Prototipo de interfaz. Jugar • Explorar • Disfrutar.</span></div></div>`;
 }
 document.querySelectorAll(".nav button").forEach(b=>b.classList.toggle("on",b.dataset.v===view));
 const mon=$("#mon");if(mon)monTick()
}
const qc=()=>{const brightness=Math.max(0,Math.min(200,Number(shaderDraft.brightness??100))),contrast=Math.max(0,Math.min(200,Number(shaderDraft.contrast??100)));return`<label for="s1">Resolución (modo 640 × 400):</label><select id="s1" data-k="res">${sl(CFG.res,S.res)}</select><label for="s2">Filtro:</label><select id="s2" data-k="fil">${sl(CFG.fil,S.fil)}</select><label>Audio:</label><label><input type="checkbox" data-k="aud" ${S.aud?"checked":""}> Alta Calidad</label><label for="s4">Frameskip:</label><select id="s4" data-k="fs">${sl(CFG.fs,S.fs)}</select><label for="sh-brightness">Brillo</label><div style="display:flex;align-items:center;gap:7px"><input id="sh-brightness" type="range" min="0" max="200" step="1" value="${brightness}" style="flex:1;min-width:0"><output id="sh-brightness-v">${brightness}%</output></div><label for="sh-contrast">Contraste</label><div style="display:flex;align-items:center;gap:7px"><input id="sh-contrast" type="range" min="0" max="200" step="1" value="${contrast}" style="flex:1;min-width:0"><output id="sh-contrast-v">${contrast}%</output></div>`};
function bindQ(){document.querySelectorAll("[data-k]").forEach(e=>e.onchange=()=>{S[e.dataset.k]=e.type==="checkbox"?e.checked:e.value;toast("Configuración guardada");if(API)fetch("/api/config",{method:"POST",body:JSON.stringify({ajustes:S})})})}
function bottom(){return`<div class="row3"><div class="box"><h3>🕒 Juegos Recientes <a data-v2="Recientes">Ver todos →</a></h3><div class="rec">${recHTML()||'<p style="color:var(--mut);font-size:13px;margin:0">Todavía no has jugado a nada.</p>'}</div></div><div class="box"><h3>⚙ Configuración Rápida</h3><div class="q">${qc()}</div><div style="display:flex;align-items:center;gap:8px;margin-top:10px"><button class="btn" id="audioMute" style="padding:0 10px">Cargando…</button><label for="audioVolume" style="color:var(--mut)">Volumen</label><input id="audioVolume" type="range" min="0" max="100" value="100" style="flex:1;min-width:75px;accent-color:var(--ac)"><output id="audioVolumeValue" style="min-width:38px;text-align:right">100%</output></div><div id="audioStatus" style="color:var(--mut);font-size:11.5px;margin-top:5px">Control de volumen NP2kai</div><button class="btn" id="quickShader" style="width:100%;margin-top:10px">▧ Shader · Efectos CRT</button></div><div class="box mon" id="mon"><div class="mst" id="mst">NP21 detenido</div><div class="r" title="La medición real requiere telemetría de fotogramas presentada por NP2kai"><span class="meter"><i id="mf"></i></span><span>FPS: <span class="v" id="vf">—</span></span></div><div class="r"><span class="meter"><i id="mc"></i></span><span>CPU: <span class="v" id="vc">—</span></span></div><div class="r"><span class="meter"><i id="mr"></i></span><span>RAM: <span class="v" id="vr">—</span></span></div><svg class="spark" viewBox="0 0 100 30" preserveAspectRatio="none"><polyline id="sp" fill="none" stroke="#2fd25a" stroke-width="1.5" points=""/></svg></div></div>`}
function renderDet(){
 const g=gm(sel);if(!g){$("#det").innerHTML='<div class="dp"><p style="padding-top:16px">Sin juegos. Copia tus discos (.hdi, .fdi, .d88…) a la carpeta de juegos.</p></div>';return}
 $("#det").innerHTML=`<div class="dp"><div class="cv" style="${cs(g)}">${g.img?"":g.t}</div><h2>${g.n}</h2>
 <div class="meta"><span>🎮</span><span>Género:</span><span>${g.g}</span><span>🖥</span><span>Modelo:</span><span>${g.m}</span><span>💾</span><span>Tamaño:</span><span>${g.s} MB</span><span>★</span><span>Jugado:</span><span>${g.p} veces</span><span style="color:var(--red)">♥</span><span>Favorito:</span><span style="color:${g.fav?"var(--red)":"var(--ac2)"}">${g.fav?"♥":"♡"}</span></div>
 <p>${g.d}</p>
 <div class="btns"><button class="btn pri" id="play">▶ Iniciar Juego</button><button class="btn" id="fav">${g.fav?"♥ Quitar de Favoritos":"♥ Añadir a Favoritos"}</button><button class="btn" id="edit">✎ Editar datos</button><button class="btn" id="info">ⓘ Ver Detalles</button><div style="display:flex;gap:8px"><button class="btn" id="cvs" style="flex:1">🖼 Carátula…</button><button class="btn" id="cvm" style="flex:1">📁 Subir imagen</button></div><input type="file" id="cvf" accept="image/*" hidden></div></div>`;
 $("#play").onclick=play;$("#fav").onclick=()=>{g.fav=g.fav?0:1;if(API)fetch("/api/fav",{method:"POST",body:JSON.stringify({id:g.id,fav:g.fav})});toast(g.fav?"Añadido a favoritos":"Quitado de favoritos");renderAll()};$("#info").onclick=details;$("#edit").onclick=editData;$("#cvs").onclick=()=>coverMenu(g.id);$("#cvm").onclick=()=>API?$("#cvf").click():toast("Requiere el puente");$("#cvf").onchange=coverUpload;
}
let folderPickerPath="",folderPickerSelected="",folderPickerHistory=[];
function folderPickerOpen(){
  if(!API)return toast("Requiere el puente");
  folderPickerPath=FOLDER||"";
  folderPickerSelected=FOLDER||"";
  folderPickerHistory=[];
  const o=$("#folderOv"); if(o)o.classList.add("on");
  folderPickerLoad(folderPickerPath);
}
function folderPickerClose(){const o=$("#folderOv");if(o)o.classList.remove("on")}
function folderPickerLoad(path){
  folderPickerPath=path||"";
  const list=$("#folderList"),pathEl=$("#folderPath"),selEl=$("#folderSelected");
  if(list)list.innerHTML='<div class="folder-empty">Cargando carpetas…</div>';
  if(pathEl)pathEl.textContent=folderPickerPath||"Este equipo";
  if(selEl)selEl.textContent=folderPickerSelected||"—";
  fetch("/api/folders?path="+encodeURIComponent(folderPickerPath)).then(r=>r.json()).then(d=>{
    if(!d.ok)throw Error(d.error||"No se pudieron listar las carpetas");
    folderPickerPath=d.path||"";
    if(pathEl)pathEl.textContent=folderPickerPath||"Este equipo";
    if(!list)return;
    list.innerHTML="";
    if(d.folders.length){
      d.folders.forEach(item=>{
        const b=document.createElement("button");
        b.className="folder-item"+(item.path===folderPickerSelected?" sel":"");
        b.innerHTML='<span class="folder-icon">📁</span><span>'+esc(item.name)+'</span>';
        b.onclick=()=>{folderPickerSelected=item.path;list.querySelectorAll(".folder-item").forEach(x=>x.classList.remove("sel"));b.classList.add("sel");if(selEl)selEl.textContent=folderPickerSelected};
        b.ondblclick=()=>{folderPickerHistory.push(folderPickerPath);folderPickerSelected=item.path;folderPickerLoad(item.path)};
        list.appendChild(b);
      });
    }else{
      list.innerHTML='<div class="folder-empty">Esta ubicación no contiene subcarpetas.</div>';
    }
    if(selEl)selEl.textContent=folderPickerSelected||"—";
  }).catch(e=>{if(list)list.innerHTML='<div class="folder-empty">'+esc(e.message||"No se pudieron listar las carpetas")+'</div>'});
}
function folderPickerBack(){
  if(folderPickerHistory.length){folderPickerLoad(folderPickerHistory.pop());return}
  if(!folderPickerPath)return;
  const parent=folderPickerPath.replace(/[\\\/]+$/,"").replace(/[\\\/][^\\\/]+$/,"");
  folderPickerLoad(parent||"");
}
function folderPickerUp(){
  if(!folderPickerPath)return;
  const clean=folderPickerPath.replace(/[\\\/]+$/,"");
  let root="";
  if(/^[A-Za-z]:$/.test(clean)) root="";
  else if(/^[A-Za-z]:[\\\/]$/.test(folderPickerPath)) root="";
  else if(/^[A-Za-z]:[\\\/]/.test(clean)){
    const parent=clean.replace(/[\\\/][^\\\/]+$/,"");
    root=/^[A-Za-z]:$/.test(parent)?parent+"\\\\":parent;
  } else {
    root=clean.replace(/[\\\/][^\\\/]+$/,"");
  }
  folderPickerHistory=[];
  folderPickerLoad(root);
}
function folderPickerUse(){
  const p=folderPickerSelected;
  if(!p)return toast("Selecciona una carpeta");
  folderPickerClose();
  PENDING_FOLDER=p;
  const e=$("#fold");if(e)e.textContent=PENDING_FOLDER;
  toast("Carpeta seleccionada. Pulsa «Usar» para cargar la biblioteca.");
}
function renderAll(){renderMain();renderDet()}
function stateRefresh(){const grid=$("#stateGrid"),status=$("#stateStatus");if(!grid||!status)return;fetch("/api/states").then(r=>r.json()).then(d=>{if(!d.ok)throw new Error(d.error||"No se pudo consultar Save State");status.textContent=d.emulator_running?"NP2kai detectado · Ranuras nativas .S00–.S09":"NP2kai no está ejecutándose · inicia un juego para guardar o cargar";grid.innerHTML=d.slots.map(x=>{const date=x.modified?new Date(x.modified*1000).toLocaleString("es-ES",{dateStyle:"medium",timeStyle:"short"}):"";const size=x.bytes?((x.bytes/1048576).toFixed(2)+" MB"):"";return `<section class="state-slot ${x.occupied?"occupied":""}"><div class="state-slot-top"><b>Ranura ${x.slot}</b><span>${x.occupied?"● Ocupada":"○ Vacía"}</span></div><div class="state-meta">${x.occupied?esc(date)+" · "+esc(size):"Sin partida guardada"}</div><div class="state-actions"><button class="btn" data-state-action="save" data-slot="${x.slot}" ${d.emulator_running?"":"disabled"}>Guardar</button><button class="btn" data-state-action="load" data-slot="${x.slot}" ${d.emulator_running&&x.occupied?"":"disabled"}>Cargar</button></div></section>`}).join("")}).catch(e=>{status.textContent=e.message;grid.innerHTML=""})}

function play(){const g=gm(sel);if(!g)return;if(API){fetch("/api/play",{method:"POST",body:JSON.stringify({id:g.id})}).then(r=>r.json()).then(j=>{if(!j.ok)return toast(j.error);g.p++;recents=[g.id,...recents.filter(x=>x!==g.id)].slice(0,12);recents_ts[g.id]=Math.floor(Date.now()/1000);toast(j.nota||j.message||("Lanzando "+g.n+" en NP2kai…"));renderAll();setTimeout(initAudioControls,700)}).catch(()=>toast("Puente no disponible"));return}toast("El lanzador no está conectado al puente de NP2kai. Inicia el frontend mediante iniciar_pc98.bat para poder abrir juegos.")}
function details(){const g=gm(sel);if(!g)return;const o=$("#ov");
 const fecha=g.mtime?new Date(g.mtime*1000).toLocaleString("es-ES",{dateStyle:"medium",timeStyle:"short"}):"—";
 const mb=g.bytes?(g.bytes/1048576).toFixed(1):g.s;
 o.innerHTML=`<div class="modal" style="max-width:580px"><h2>${esc(g.n)}</h2>
 <div class="dl"><span>Archivo</span><b>${esc(g.file||"—")}</b><span>Carpeta</span><b>${esc(g.dir||"—")}</b><span>Tamaño</span><b>${mb} MB</b><span>Fecha</span><b>${esc(fecha)}</b><span>Jugado</span><b>${g.p} ${g.p===1?"vez":"veces"}</b><span>Datos</span><b>${g.custom?"personalizados":"por defecto, sin editar"}</b></div>
 <p style="color:var(--mut);line-height:1.45">${esc(g.d)}</p>
 <div class="mv"><button class="btn" id="dedit" style="flex:1">✎ Editar datos</button><button class="btn" id="drev" style="flex:1">📂 Abrir carpeta</button></div>
 <button class="btn" id="cl" style="width:100%;margin-top:8px">Cerrar</button></div>`;
 o.classList.add("on");$("#cl").onclick=()=>o.classList.remove("on");
 $("#dedit").onclick=()=>{o.classList.remove("on");editData()};
 $("#drev").onclick=()=>jpost("/api/reveal",{id:g.id}).then(r=>{if(!r.ok)toast(r.error)})}
function editData(){const g=gm(sel);if(!g)return;
 if(!API)return toast("Requiere el puente");
 const gens=[...new Set([...G.map(x=>x.g),"RPG","Novela Visual","Shooter","Simulación","Aventura","Puzzle","Estrategia","Acción"].filter(Boolean))];
 const mods=[...new Set([...G.map(x=>x.m),"PC-8801","PC-9801","PC-9801VX","PC-9801VM","PC-9821","PC-9821Xa"].filter(Boolean))];
 const limpio=v=>v&&!v.startsWith("Disco:")?v:"";
 const o=$("#ov");
 o.innerHTML=`<div class="modal" style="max-width:640px"><h2>✎ Datos de «${esc(g.n)}»</h2>
 <div class="frm">
  <label for="dn">Nombre</label><input id="dn" maxlength="120" value="${esc(g.n)}" placeholder="Nombre en la lista">
  <label for="dt">Título original</label><input id="dt" maxlength="120" value="${esc(g.t===g.n?"":g.t)}" placeholder="日本語 o nombre alternativo">
  <label for="dg">Género</label><input id="dg" list="lgen" maxlength="60" value="${esc(g.g==="Sin clasificar"?"":g.g)}" placeholder="RPG, Shooter, Novela Visual…">
  <datalist id="lgen">${gens.map(x=>`<option value="${esc(x)}">`).join("")}</datalist>
  <label for="dm">Modelo</label><input id="dm" list="lmod" maxlength="60" value="${esc(g.m==="PC-98"?"":g.m)}" placeholder="PC-9801VX, PC-9821…">
  <datalist id="lmod">${mods.map(x=>`<option value="${esc(x)}">`).join("")}</datalist>
  <label for="dd">Descripción</label><textarea id="dd" rows="4" maxlength="600" placeholder="Sinopsis, idioma, notas…">${esc(limpio(g.d))}</textarea>
  <div class="hint">Si dejas un campo vacío vuelve al valor por defecto. Se guarda en datos.json; el disco no se modifica.</div>
 </div>
 <div class="mv"><button class="btn pri" id="dsave" style="flex:1">Guardar</button><button class="btn" id="dreset" style="flex:0 0 auto;padding:0 16px">Restablecer</button><button class="btn" id="dclose" style="flex:0 0 auto;padding:0 16px">Cancelar</button></div></div>`;
 o.classList.add("on");
 const val=id=>{const e=$(id);return e?e.value.trim():""};
 $("#dclose").onclick=()=>o.classList.remove("on");
 $("#dreset").onclick=()=>jpost("/api/meta",{id:g.id,data:null}).then(r=>{if(!r.ok)return toast(r.error);o.classList.remove("on");toast("Datos restablecidos");return reload()}).then(()=>renderAll());
 $("#dsave").onclick=()=>jpost("/api/meta",{id:g.id,data:{n:val("#dn"),t:val("#dt"),g:val("#dg"),m:val("#dm"),d:val("#dd")}}).then(r=>{
  if(!r.ok)return toast(r.error||"No se pudo guardar");
  o.classList.remove("on");toast("Datos guardados");return reload()}).then(()=>renderAll());
 $("#dn").focus()}
function pick(id){sel=id;renderAll();shaderLoadProfiles()}
document.addEventListener("click",e=>{
 const stateBtn=e.target.closest("[data-state-action]");
 if(stateBtn){const action=stateBtn.dataset.stateAction,slot=Number(stateBtn.dataset.slot);
  if(action==="save"&&!confirm("¿Guardar el estado actual en la ranura "+slot+"? Si ya está ocupada, se sobrescribirá."))return;
  if(action==="load"&&!confirm("¿Cargar la ranura "+slot+"? Esto reemplazará el estado actual."))return;
  stateBtn.disabled=true;
  fetch("/api/state/"+action,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({slot})}).then(r=>r.json()).then(d=>{if(!d.ok)throw new Error(d.error||"Operación no completada");toast(d.message);setTimeout(stateRefresh,1200);setTimeout(stateRefresh,2600)}).catch(err=>toast(err.message)).finally(()=>{stateBtn.disabled=false});
  return;
 }
 if(e.target.closest("#stateRefresh")){stateRefresh();return}
 const t=e.target;
 if(t.closest("#quickShader")){shaderOpen();return}
 const mi=t.closest(".mi");document.querySelectorAll(".mi").forEach(x=>{if(x!==mi)x.classList.remove("open")});
 if(mi&&t.closest(":scope>button,.mi>button")&&!t.dataset.m){mi.classList.toggle("open");return}
 const mb=t.closest("[data-m]");if(mb){mi&&mi.classList.remove("open");const a=mb.dataset.m;
  if(a==="Iniciar juego")play();else if(a==="Añadir a favoritos")$("#fav").click();else if(a==="Carátula…")coverMenu(sel);else if(a==="Editar datos")editData();else if(a==="Ver detalles")details();else if(a==="Preferencias"){view="Configuración";renderMain()}else if(a==="Controles"){view="Controles";renderMain()}else if(a==="Shader…"){shaderOpen()}else if(a==="Acerca de"){view="Acerca de";renderMain()}else if(a==="Añadir carpeta de juegos"){view="Configuración";renderMain();setTimeout(()=>{const b=$("#fsel");b&&b.click()},60)}else if(a==="Salir")toast("Cierra la pestaña para salir");else toast(a)
  return}
 const w=t.closest("[data-w]");if(w){const a=w.dataset.w;
   if(window.pc98win){if(a==="min")pc98win.min();else if(a==="max")pc98win.max();else pc98win.close();return}
   if(a==="max")document.documentElement.requestFullscreen?.().catch(()=>toast("Pantalla completa no disponible"));else toast(a==="min"?"Minimizar (demo)":"Cerrar (demo)");return}
 const nv=t.closest("[data-v]");if(nv){view=nv.dataset.v;renderMain();return}
 const v2=t.closest("[data-v2]");if(v2){view=v2.dataset.v2;renderMain();return}
 const md=t.closest("[data-mode]");if(md){mode=md.dataset.mode;renderMain();return}
 const lg=t.closest("[data-lgen]");if(lg){gen=lg.dataset.lgen;view="Biblioteca";renderMain();return}
 const ex=t.closest("[data-ex]");if(ex){toast("Instalado: "+ex.dataset.ex);ex.textContent="✓ Instalado";return}
 const cvb=t.closest("[data-cover]");if(cvb){e.preventDefault();coverMenu(cvb.dataset.cover);return}
 const c=t.closest("[data-id]");if(c){pick(c.dataset.id)}
});
document.addEventListener("keydown",e=>{
 if((e.key==="Enter"||e.key===" ")&&e.target.classList&&e.target.classList.contains("card")){e.preventDefault();pick(e.target.dataset.id)}
});
document.addEventListener("dblclick",e=>{if(e.target.closest("[data-cover]"))return;if(e.target.closest(".card"))play()});
const HIST=[];
function monTick(){
 if(!$("#mon"))return;
 const set=(id,v)=>{const e=document.getElementById(id);if(e)e.textContent=v};
 const bar=(id,pct)=>{const e=document.getElementById(id);if(e)e.style.width=Math.max(0,Math.min(100,pct))+"%"};
 const st=document.getElementById("mst");
 if(!API){set("vf","N/D");set("vc","—");set("vr","—");bar("mf",0);bar("mc",0);bar("mr",0);if(st)st.textContent="Requiere el puente";return}
 fetch("/api/proc").then(r=>r.json()).then(p=>{
  set("vf",p.running&&p.fps!=null?String(Math.round(p.fps)):"—");bar("mf",p.running?Math.min(100,(p.fps||0)/60*100):0);
  if(p.running){
   set("vc",p.cpu==null?"—":p.cpu.toFixed(0)+"%");
   set("vr",p.ram==null?"—":Math.round(p.ram)+" MB");
   bar("mc",p.cpu||0);bar("mr",Math.min(100,(p.ram||0)/8));
   if(st)st.innerHTML='<b style="color:var(--ok)">● En ejecución</b> · '+esc((p.names||[]).join(", "))+(p.pid?" · PID "+p.pid:"");
   HIST.push(p.cpu||0);if(HIST.length>40)HIST.shift();
  }else{
   set("vc","—");set("vr","—");bar("mc",0);bar("mr",0);
   if(st)st.textContent="NP21 detenido";
   HIST.length=0;
  }
  const sp=document.getElementById("sp");
  if(sp)sp.setAttribute("points",HIST.map((v,i)=>`${i*100/39},${30-Math.min(30,v*0.28)}`).join(" "));
 }).catch(()=>{if(st)st.textContent="Sin datos"});
}
setInterval(monTick,1000);
let site="myabandonware",catPage=1,pt=null,lastFound=-1,lastImp=-1;
const SITEURL={myabandonware:"https://www.myabandonware.com/browse/platform/pc98/",romsfun:"https://romsfun.com/roms/nec-pc-9801/"};
const jpost=(u,b)=>fetch(u,{method:"POST",body:JSON.stringify(b||{})}).then(r=>r.json());
function reload(){return fetch("/api/games").then(r=>r.json()).then(j=>{G=j.games;recents=j.recents;recents_ts=j.recents_ts||{};FOLDER=j.carpeta||FOLDER;if(!gm(sel))sel=(G[0]||{}).id;renderAll();shaderLoadProfiles()})}
function catPagerRender(pages){
 const p=$("#catPager");if(!p)return;
 if(!(pages>1)){p.innerHTML="";return}
 const cur=Math.min(Math.max(1,catPage),pages);
 const nums=[];
 const push=n=>{if(n>=1&&n<=pages&&!nums.includes(n))nums.push(n)};
 push(1);push(2);push(3);
 for(let i=cur-1;i<=cur+2;i++)push(i);
 push(pages-1);push(pages);
 nums.sort((a,b)=>a-b);
 let html="",prev=0;
 for(const n of nums){
  if(prev&&n-prev>1)html+=`<span class="pgx">…</span>`;
  html+=`<button class="pgb${n===cur?" on":""}" data-pg="${n}">${n}</button>`;
  prev=n;
 }
 p.innerHTML=`<div class="pager">
  <button class="pgb" data-pg="1" ${cur<=1?"disabled":""}>«</button>
  <button class="pgb" data-pg="${cur-1}" ${cur<=1?"disabled":""}>‹</button>
  ${html}
  <button class="pgb" data-pg="${cur+1}" ${cur>=pages?"disabled":""}>›</button>
  <button class="pgb" data-pg="${pages}" ${cur>=pages?"disabled":""}>»</button>
  <label class="pggoto">Ir a la página <input type="number" id="pgNum" min="1" max="${pages}" value="${cur}"> / ${pages}</label>
 </div>`;
 p.querySelectorAll("[data-pg]").forEach(b=>b.onclick=()=>{const n=+b.dataset.pg;if(n>=1&&n<=pages&&n!==catPage){catPage=n;loadCat()}});
 const gi=$("#pgNum");
 if(gi)gi.onchange=()=>{const n=Math.min(Math.max(1,+gi.value||1),pages);if(n!==catPage){catPage=n;loadCat()}};
}
function loadCat(){
 const c=$("#cat");if(!c)return;
 if(!API){c.innerHTML='<p style="color:var(--mut)">Requiere el puente (pc98_launcher.py).</p>';return}
 c.innerHTML='<p style="color:var(--mut)">Cargando…</p>';
 catPagerRender(0);
 fetch("/api/catalog?site="+site+"&page="+catPage).then(r=>r.json()).then(j=>{
  const e=$("#cat");if(!e)return;
  e.innerHTML=j.items.length?j.items.map(x=>`<a class="card" href="${x.u}" target="_blank" rel="noopener noreferrer"><div class="cv" style="background:#000 url('${x.i}') center/cover"></div><div class="cap">${x.t}</div></a>`).join(""):`<p style="color:var(--mut)">${j.error||"Sin resultados."} Usa «Abrir sitio».</p>`;
  catPagerRender(j.pages||1);
 }).catch(()=>{const e=$("#cat");if(e)e.innerHTML="<p>Error de red</p>";catPagerRender(0)})
}
function importFiles(fs){[...fs].forEach(f=>fetch("/api/import?name="+encodeURIComponent(f.name),{method:"POST",body:f}).then(r=>r.json()).then(r=>{toast(r.ok?"Importado: "+r.added.join(", "):r.error);reload();pollCover()}))}
let cvFor=null;
function coverMenu(id){
 if(!API)return toast("Requiere el puente");
 const g=gm(id||sel);if(!g)return;
 cvFor=g.id;pick(g.id);
 const base=(g.file||g.n).replace(/\.[^.]+$/,"");
 const prev=g.img?`<div class="cvprev" style="${cs(g)}"></div>`:`<div class="cvprev">Sin carátula</div>`;
 const nota=g.img?`Carátula actual guardada junto al disco.`:`Ahora se muestra el degradado con el título.`;
 const o=$("#ov");
 o.innerHTML=`<div class="modal" style="max-width:560px"><h2>🖼 Carátula de «${esc(g.n)}»</h2>
 <div style="display:flex;gap:16px;align-items:flex-start;flex-wrap:wrap">
  <div style="flex:0 0 auto">${prev}</div>
  <div style="flex:1;min-width:200px;display:flex;flex-direction:column;gap:8px">
   <button class="btn pri" id="cvpick">📁 Elegir imagen…</button>
   <button class="btn" id="cvfind">🔍 Buscar en internet</button>
   ${g.img?'<button class="btn" id="cvdel">🗑 Quitar carátula</button>':""}
   <button class="btn" id="cvclose">Cerrar</button>
  </div>
 </div>
 <p style="color:var(--mut);font-size:12.5px;line-height:1.45;margin:12px 0 0">${nota} PNG, JPG o WebP hasta 8 MB. Se guarda como <b>${esc(base)}.png/.jpg</b> en la carpeta del juego; el disco no se modifica.</p>
 <input type="file" id="cvin" accept="image/png,image/jpeg,image/webp" hidden></div>`;
 o.classList.add("on");
 const close=()=>o.classList.remove("on");
 $("#cvclose").onclick=close;
 $("#cvpick").onclick=()=>$("#cvin").click();
 $("#cvin").onchange=e=>{const f=e.target.files[0];if(!f)return;
  if(f.size>8000000)return toast("Imagen demasiado grande (máximo 8 MB)");
  toast("Guardando carátula…");
  fetch("/api/cover/upload?id="+cvFor,{method:"POST",body:f}).then(r=>r.json()).then(r=>{
   toast(r.ok?"Carátula guardada":r.error||"No se pudo guardar");if(r.ok)close();reload()}).catch(()=>toast("Error de red"))};
 $("#cvfind").onclick=()=>{close();coverSearch(cvFor)};
 if(g.img)$("#cvdel").onclick=()=>{
  if(!confirm("¿Quitar la carátula de «"+g.n+"»? Se borra solo la imagen; el juego no se toca."))return;
  jpost("/api/cover/remove",{id:g.id}).then(r=>{toast(r.ok?"Carátula quitada":r.error);if(r.ok)close();reload()})};
}
function coverSearch(gid){if(!API)return toast("Requiere el puente");const g=gm(gid||sel),o=$("#ov");if(!g)return;
 o.innerHTML=`<div class="modal" style="max-width:720px"><h2>Carátula: ${esc(g.n)}</h2><div id="cl2" style="color:var(--mut)">Buscando…</div><button class="btn" id="cl" style="width:100%;margin-top:12px">Cerrar</button></div>`;o.classList.add("on");$("#cl").onclick=()=>o.classList.remove("on");
 fetch("/api/cover/search?id="+g.id).then(r=>r.json()).then(j=>{const c=$("#cl2");if(!j.items.length){c.innerHTML='Sin resultados. Usa <b>📁 Elegir imagen…</b> para poner una tuya.';return}
  c.innerHTML=`<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(110px,1fr));gap:8px">${j.items.map((x,i)=>`<button class="card" data-ci="${i}"><img src="${esc(x.u)}" referrerpolicy="no-referrer" style="width:100%;aspect-ratio:3/4;object-fit:cover" alt=""><div class="cap">${esc(x.s)}<small>${esc(x.t)}</small></div></button>`).join("")}</div>`;
  c.querySelectorAll("[data-ci]").forEach(b=>b.onclick=()=>jpost("/api/cover/set",{id:g.id,url:j.items[+b.dataset.ci].u}).then(r=>{toast(r.ok?"Carátula guardada":r.error);o.classList.remove("on");reload()}))}).catch(()=>{$("#cl2").textContent="Error de red"})}
function coverUpload(e){const f=e.target.files[0];if(!f)return;fetch("/api/cover/upload?id="+sel,{method:"POST",body:f}).then(r=>r.json()).then(r=>{toast(r.ok?"Carátula guardada":r.error);reload()})}
function coverAll(){jpost("/api/cover/all").then(()=>{toast("Buscando carátulas…");pollCover()})}
function pollCover(){clearTimeout(pt);if(!API)return;fetch("/api/cover/progress").then(r=>r.json()).then(p=>{const e=$("#cvst");if(e&&(p.running||p.total))e.textContent=(p.running?"Buscando… ":"Listo: ")+p.done+"/"+p.total+" · encontradas "+p.found;if(p.found!==lastFound||p.imp!==lastImp){if(lastImp>=0&&p.imp>lastImp)toast("Nuevo juego importado: "+p.last);lastFound=p.found;lastImp=p.imp;reload()}if(p.running)pt=setTimeout(pollCover,2500)}).catch(()=>{})}
fetch("/api/games").then(r=>r.ok?r.json():Promise.reject()).then(j=>{API=true;pollCover();setInterval(pollCover,5000);G=j.games;recents=j.recents;recents_ts=j.recents_ts||{};FOLDER=j.carpeta||"";Object.assign(S,j.ajustes||{});S.res=RESOLUTION_LABELS[S.res]||S.res;if(!CFG.res.includes(S.res))S.res="640 × 400";if(!CFG.fil.includes(S.fil))S.fil=CFG.fil[0];if(!CFG.fs.includes(S.fs))S.fs=CFG.fs[0];sel=(G[0]||{}).id;renderAll();shaderLoadProfiles();if(!G.length)toast("Carpeta de juegos vacía")}).catch(()=>renderAll());
</script>
</body>
</html>
'''

BASE = os.path.dirname(os.path.abspath(__file__))
APP_DATA_DIR = os.path.abspath(os.environ.get("PC98_DATA_DIR") or os.path.join(
    os.environ.get("APPDATA") or os.path.expanduser("~"), "NEC PC-98 Emulador"))
os.makedirs(APP_DATA_DIR, exist_ok=True)

def _migrate_legacy_file(source, destination):
    """Copia datos antiguos al perfil del usuario sin sobrescribir los nuevos."""
    if os.path.isfile(source) and not os.path.exists(destination):
        try:
            os.makedirs(os.path.dirname(destination), exist_ok=True)
            shutil.copy2(source, destination)
        except OSError:
            pass

OVERLAY_ROUTES = {
    "/overlay": ("index.html", "text/html; charset=utf-8"),
    "/overlay/": ("index.html", "text/html; charset=utf-8"),
    "/overlay/index.html": ("index.html", "text/html; charset=utf-8"),
    "/overlay/styles.css": ("styles.css", "text/css; charset=utf-8"),
    "/overlay/app.js": ("app.js", "application/javascript; charset=utf-8"),
}
FPS_STATS_PATH = os.path.join(APP_DATA_DIR, "runtime", "np2-fps.json")
CFG_PATH = os.path.join(BASE, "config.json")
DB_PATH = os.path.join(APP_DATA_DIR, "datos.json")
EXT = {".hdi", ".nhd", ".thd", ".fdi", ".d88", ".88d", ".hdm", ".nfd", ".xdf",
       ".dup", ".tfd", ".d98", ".98d", ".hdd", ".fdd"}
IMG = (".png", ".jpg", ".jpeg", ".webp")
LOCK = threading.Lock()
CRT_CONTROL_LOCK = threading.Lock()
COVERS = {}

CRT_CONTROL_PATH = os.path.join(APP_DATA_DIR, "crt_control.json")
_migrate_legacy_file(os.path.join(BASE, "datos.json"), DB_PATH)
_migrate_legacy_file(os.path.join(BASE, "crt_control.json"), CRT_CONTROL_PATH)
_migrate_legacy_file(os.path.join(BASE, "runtime", "np2-fps.json"), FPS_STATS_PATH)
ACTIVE_GAME_ID = ""
CRT_DEFAULTS = {
    "enabled": True, "scanEnabled": True, "scan": 28,
    "maskEnabled": True, "mask": 12, "vignetteEnabled": True,
    "vignette": 18, "glowEnabled": True, "glow": 10,
    "curvatureEnabled": False, "curvature": 0,
    "brightness": 100, "contrast": 100
}
CONTROL_DEFAULTS = {**CRT_DEFAULTS, "volume": 100, "muted": False, "multiple": 8}

def shader_clean(profile):
    if not isinstance(profile, dict):
        return None, "Perfil CRT no válido"
    bool_keys = {"enabled", "scanEnabled", "maskEnabled", "vignetteEnabled", "glowEnabled", "curvatureEnabled"}
    ranges = {"scan": (0, 100), "mask": (0, 100), "vignette": (0, 100), "glow": (0, 100), "curvature": (0, 100), "brightness": (0, 200), "contrast": (0, 200)}
    clean = {}
    for key in bool_keys:
        if key in profile:
            clean[key] = bool(profile[key])
    for key, (low, high) in ranges.items():
        if key in profile:
            try:
                clean[key] = max(low, min(high, int(profile[key])))
            except (TypeError, ValueError):
                return None, "Parámetro CRT no válido: " + key
    return clean, ""

def shader_effective_profile(profiles, gid):
    result = dict(CRT_DEFAULTS)
    result.update(profiles.get("global") or {})
    if gid:
        result.update((profiles.get("games") or {}).get(str(gid)) or {})
    return result

def write_crt_control(profile):
    """Publica controles completos mediante reemplazo atómico para NP2kai."""
    with CRT_CONTROL_LOCK:
        values = dict(CONTROL_DEFAULTS)
        previous = load(CRT_CONTROL_PATH, {})
        if isinstance(previous, dict):
            values.update(previous)
        values.update(profile or {})
        payload = {key: values.get(key, default) for key, default in CONTROL_DEFAULTS.items()}
        tmp = CRT_CONTROL_PATH + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as stream:
            json.dump(payload, stream, ensure_ascii=True, separators=(",", ":"))
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(tmp, CRT_CONTROL_PATH)
        return payload



def load(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def save(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


def find_emulator(search_dir=None):
    dirs = []
    if search_dir:
        dirs.append(os.path.abspath(search_dir))
    if BASE not in dirs:
        dirs.append(BASE)
    patterns = ("np2kai*.exe", "np21kai*.exe", "np2*.exe", "np21*.exe")
    for directory in dirs:
        for pat in patterns:
            for p in glob.glob(os.path.join(directory, pat)):
                name = os.path.basename(p).lower()
                if "puente" not in name and "debug" not in name:
                    return os.path.abspath(p)
    return ""


def config():
    c = load(CFG_PATH, None)
    if c is None:
        c = {"emulador": find_emulator(), "carpeta_juegos": "juegos", "puerto": 8098}
        save(CFG_PATH, c)
    else:
        exe = c.get("emulador", "")
        if exe and not os.path.isabs(exe):
            exe = os.path.abspath(os.path.join(BASE, exe))
        if not exe or not os.path.isfile(exe):
            previous_dir = os.path.dirname(os.path.abspath(exe)) if exe else BASE
            detected = find_emulator(previous_dir)
            if detected:
                exe = os.path.abspath(detected)
        if exe and exe != c.get("emulador"):
            c["emulador"] = exe
            save(CFG_PATH, c)
    return c


def games_dir(c):
    d = c.get("carpeta_juegos", "juegos")
    return d if os.path.isabs(d) else os.path.join(BASE, d)


def contenedor(c=None):
    """Ruta de GamingOverlayHost.exe, el contenedor que dibuja el overlay CRT.

    Los juegos se abren dentro del contenedor (el lanza NP2kai como hijo) para
    que CRT, overlay y Save State vayan juntos. Se busca junto al emulador
    configurado, que es donde se despliega el par, y admite las claves
    "contenedor" (config.json) y GAMING_OVERLAY_HOST como override.
    """
    c = c or config()
    candidates = []
    emu = c.get("emulador", "")
    if emu:
        candidates.append(os.path.join(os.path.dirname(os.path.abspath(emu)), "GamingOverlayHost.exe"))
    extra = c.get("contenedor", "") or os.environ.get("GAMING_OVERLAY_HOST", "")
    if extra:
        candidates.append(extra if os.path.isabs(extra) else os.path.abspath(os.path.join(BASE, extra)))
    candidates.append(os.path.join(BASE, "GamingOverlayHost.exe"))
    for path in candidates:
        if path and os.path.isfile(path):
            return os.path.abspath(path)
    return ""


def scan():
    c, db = config(), load(DB_PATH, {})
    root = games_dir(c)
    os.makedirs(root, exist_ok=True)
    favs, played, meta = set(db.get("fav", [])), db.get("jugado", {}), db.get("meta", {})
    out = []
    COVERS.clear()
    for dp, _, files in os.walk(root):
        for fn in sorted(files):
            stem, ext = os.path.splitext(fn)
            if ext.lower() not in EXT:
                continue
            full = os.path.join(dp, fn)
            gid = hashlib.md5(os.path.relpath(full, root).lower().encode()).hexdigest()[:10]
            h = int(gid, 16) % 360
            m = meta.get(gid) or meta.get(fn, {})
            g = {"id": gid, "n": m.get("n") or stem, "t": m.get("t") or stem,
                 "g": m.get("g") or "Sin clasificar", "m": m.get("m") or "PC-98",
                 "s": round(os.path.getsize(full) / 1048576, 1),
                 "p": played.get(gid, 0), "fav": 1 if gid in favs else 0,
                 "c": f"linear-gradient(160deg,hsl({h},55%,30%),hsl({(h + 50) % 360},60%,60%))",
                 "d": m.get("d") or f"Disco: {fn}", "path": full,
                 "custom": 1 if gid in meta else 0}
            for e in IMG:
                cp = os.path.join(dp, stem + e)
                if os.path.exists(cp):
                    COVERS[gid] = cp
                    g["img"] = f"/covers/{gid}"
                    break
            out.append(g)
    return out


def api_games():
    gs = scan()
    ids = {g["id"] for g in gs}
    db = load(DB_PATH, {})
    rec = [i for i in db.get("recientes", []) if i in ids]
    out = []
    for g in gs:
        item = {k: v for k, v in g.items() if k != "path"}
        item["file"] = os.path.basename(g["path"])
        item["dir"] = os.path.dirname(g["path"])
        item["bytes"] = os.path.getsize(g["path"])
        item["mtime"] = int(os.path.getmtime(g["path"]))
        out.append(item)
    return {"games": out, "recents": rec, "recents_ts": db.get("recientes_ts", {}),
            "ajustes": db.get("ajustes", {}),
            "carpeta": games_dir(config())}


def api_play(gid):
    global ACTIVE_GAME_ID
    c = config()
    exe = c.get("emulador", "")
    if not exe or not os.path.isfile(exe):
        return {"ok": False, "error": "No se encontró NP2kai. Comprueba config.json y la carpeta del emulador."}
    g = next((x for x in scan() if x["id"] == gid), None)
    if not g:
        return {"ok": False, "error": "Juego no encontrado"}
    with LOCK:
        db0 = load(DB_PATH, {})
    perfil = db0.get("perfiles", {}).get(str(gid)) or db0.get("ajustes", {})
    _, ign = aplicar_perfil(perfil)
    try:
        profiles = db0.get("shader_profiles", {"global": {}, "games": {}})
        control_profile = shader_effective_profile(profiles, gid)
        control_profile.update(db0.get("quick_settings", {}))
        resolution_map = {"320 × 200": 4, "480 × 300": 6, "640 × 400": 8,
                          "800 × 500": 10, "960 × 600": 12, "1280 × 800": 16,
                          "1920 × 1200": 24, "2560 × 1600": 32,
                          "×4": 4, "×6": 6, "×8": 8, "×10": 10,
                          "×12": 12, "×16": 16, "×24": 24, "×32": 32}
        if isinstance(perfil, dict) and perfil.get("res") in resolution_map:
            control_profile["multiple"] = resolution_map[perfil["res"]]
        write_crt_control(control_profile)
        env = os.environ.copy()
        env["NP2KAI_CRT_CONTROL_FILE"] = CRT_CONTROL_PATH
        os.makedirs(os.path.dirname(FPS_STATS_PATH), exist_ok=True)
        stats_path = FPS_STATS_PATH
        env["NP2KAI_CRT_STATS_FILE"] = stats_path
        expected = os.path.basename(exe).lower()
        running = [(pid, name) for pid, name in _win_procs([expected]) if name.lower() == expected]
        host = contenedor(c)
        if not running and host and _host_running():
            # El contenedor ya esta abierto y su NP2kai todavia no publica
            # ventana (justo al arrancar): esperarlo en vez de abrir un
            # segundo contenedor encima.
            running = _wait_emulator(expected, 12.0)
            if running:
                deadline = time.time() + 8.0
                while time.time() < deadline and not _np2_main_window()[0]:
                    time.sleep(0.25)
        if running:
            payload = (os.path.abspath(g["path"]) + "\x00").encode("utf-16-le")
            ok, error = _np2_window_copydata(0x50433938, payload)
            if not ok:
                return {"ok": False, "error": "No se pudo cambiar el disco en NP2kai: " + error}
            message = "Juego cambiado: " + g["n"]
        else:
            try:
                if os.path.exists(stats_path):
                    os.remove(stats_path)
            except OSError:
                pass
            if host:
                # Dentro del contenedor: el abre NP2kai como hijo y dibuja el
                # CRT/overlay encima. Le pasamos el disco, el emulador exacto y
                # crt_control.json para que brillo/contraste/filtros del
                # frontend se apliquen a la capa CRT del contenedor.
                subprocess.Popen([host, "--disk", os.path.abspath(g["path"]),
                                  "--emulator", os.path.abspath(exe),
                                  "--crt", CRT_CONTROL_PATH],
                                 cwd=os.path.dirname(host), env=env)
                message = "Iniciando " + g["n"] + " en el contenedor"
            else:
                subprocess.Popen([exe, os.path.abspath(g["path"])], cwd=os.path.dirname(os.path.abspath(exe)), env=env)
                message = "Iniciando " + g["n"] + " en NP2kai"
        ACTIVE_GAME_ID = str(gid)
    except Exception as e:
        return {"ok": False, "error": "No se pudo preparar el control o abrir/cambiar el juego: " + str(e)}
    with LOCK:
        db = load(DB_PATH, {})
        db.setdefault("jugado", {})[gid] = db.get("jugado", {}).get(gid, 0) + 1
        db["recientes"] = [gid] + [i for i in db.get("recientes", []) if i != gid][:11]
        db.setdefault("recientes_ts", {})[gid] = int(time.time())
        save(DB_PATH, db)
    r = {"ok": True, "message": message}
    if ign:
        r["nota"] = "NP21/W no admite " + ", ".join(ign)
    return r

def api_played(gid):
    """Marca un juego como jugado sin lanzarlo.

    Lo usa el contenedor cuando NP2kai es su hijo: el lanzamiento no pasa por
    /api/play, pero los recientes del frontend tienen que moverse igual.
    """
    gid = str(gid or "")
    if not gid:
        return {"ok": False, "error": "Falta el juego."}
    with LOCK:
        db = load(DB_PATH, {})
    db.setdefault("jugado", {})[gid] = db.get("jugado", {}).get(gid, 0) + 1
    db["recientes"] = [gid] + [i for i in db.get("recientes", []) if i != gid][:11]
    db.setdefault("recientes_ts", {})[gid] = int(time.time())
    with LOCK:
        save(DB_PATH, db)
    return {"ok": True}


def api_gamepath(gid):
    """Ruta absoluta de un juego en texto plano, para que el contenedor lo lance."""
    g = next((x for x in scan() if x["id"] == str(gid)), None)
    return os.path.abspath(g["path"]) if g else ""


def api_fav(gid, fav):
    with LOCK:
        db = load(DB_PATH, {})
        s = set(db.get("fav", []))
        (s.add if fav else s.discard)(gid)
        db["fav"] = sorted(s)
        save(DB_PATH, db)
    return {"ok": True}


CAMPOS = {"n": 120, "t": 120, "g": 60, "m": 60, "d": 600}


def limpiar(v, n):
    """Quita saltos y caracteres de control; recorta al largo permitido."""
    return re.sub(r"[\x00-\x1f]", " ", str(v or "")).strip()[:n]


def api_meta(gid, data):
    """Guarda los datos editables de un juego. Los campos vacios vuelven al valor por defecto."""
    g = next((x for x in scan() if x["id"] == gid), None)
    if not g:
        return {"ok": False, "error": "Juego no encontrado"}
    data = data or {}
    campos = {k: limpiar(data.get(k), n) for k, n in CAMPOS.items()}
    with LOCK:
        db = load(DB_PATH, {})
        meta = db.setdefault("meta", {})
        meta.pop(os.path.basename(g["path"]), None)  # entrada vieja por nombre de archivo
        if any(campos.values()):
            meta[gid] = {k: v for k, v in campos.items() if v}
        else:
            meta.pop(gid, None)
        save(DB_PATH, db)
    return {"ok": True, "datos": campos, "personalizado": 1 if any(campos.values()) else 0}


def api_reveal(gid):
    """Abre el Explorador con el disco seleccionado."""
    g = next((x for x in scan() if x["id"] == gid), None)
    if not g:
        return {"ok": False, "error": "Juego no encontrado"}
    try:
        subprocess.Popen(f'explorer /select,"{os.path.normpath(g["path"])}"')
        return {"ok": True}
    except Exception as e:
        return {"ok": False, "error": str(e)}


_NPROC = {"prev": {}}
INVALID_HANDLE = (1 << 64) - 1
# np21nt_x64.exe, np2kai.exe, np21w.exe… pero no np2debug-mcp-server.exe
PROC_RE = re.compile(r"^np2[0-9a-z_]*(?:\.exe)?$", re.I)


def _win_procs(extra=()):
    """Lista (pid, nombre) de los procesos que son el emulador NP2/NP21."""
    import ctypes
    from ctypes import wintypes as wt

    class PE(ctypes.Structure):
        _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ProcessID", wt.DWORD),
                    ("th32DefaultHeapID", ctypes.c_size_t), ("th32ModuleID", wt.DWORD),
                    ("cntThreads", wt.DWORD), ("th32ParentProcessID", wt.DWORD),
                    ("pcPriClassBase", ctypes.c_long), ("dwFlags", wt.DWORD),
                    ("szExeFile", ctypes.c_char * 260)]

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateToolhelp32Snapshot.restype = wt.HANDLE
    k32.CreateToolhelp32Snapshot.argtypes = [wt.DWORD, wt.DWORD]
    k32.Process32First.argtypes = [wt.HANDLE, ctypes.POINTER(PE)]
    k32.Process32Next.argtypes = [wt.HANDLE, ctypes.POINTER(PE)]
    snap = k32.CreateToolhelp32Snapshot(0x2, 0)  # TH32CS_SNAPPROCESS
    if not snap or snap == INVALID_HANDLE:
        return []
    out = []
    extra = {x.lower() for x in extra if x}
    try:
        e = PE()
        e.dwSize = ctypes.sizeof(e)
        ok = k32.Process32First(snap, ctypes.byref(e))
        while ok:
            nm = e.szExeFile.decode("mbcs", "ignore")
            if PROC_RE.match(nm) or nm.lower() in extra:
                out.append((int(e.th32ProcessID), nm))
            ok = k32.Process32Next(snap, ctypes.byref(e))
    finally:
        k32.CloseHandle(snap)
    return out


def _host_running():
    """True si el contenedor GamingOverlayHost.exe ya esta abierto."""
    return bool(_win_procs(["gamingoverlayhost.exe"]))


def _wait_emulator(expected, seconds):
    """Espera a que exista el proceso del emulador y devuelve sus (pid, nombre)."""
    deadline = time.time() + seconds
    while time.time() < deadline:
        found = [(pid, name) for pid, name in _win_procs([expected]) if name.lower() == expected]
        if found:
            return found
        time.sleep(0.25)
    return []


def _proc_exe(pid):
    """Ruta completa del ejecutable de un proceso."""
    import ctypes
    from ctypes import wintypes as wt

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
    k32.OpenProcess.restype = wt.HANDLE
    k32.QueryFullProcessImageNameW.argtypes = [wt.HANDLE, wt.DWORD, wt.LPWSTR,
                                               ctypes.POINTER(wt.DWORD)]
    k32.QueryFullProcessImageNameW.restype = wt.BOOL
    k32.CloseHandle.argtypes = [wt.HANDLE]
    h = k32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not h:
        return ""
    try:
        buf = ctypes.create_unicode_buffer(32768)
        size = wt.DWORD(len(buf))
        if not k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(size)):
            return ""
        return buf.value
    finally:
        k32.CloseHandle(h)


def _emulator_exe():
    """NP2kai en ejecución o, si no corre, el configurado en config.json.

    Los Save State viven junto al ejecutable, así que usar la ruta real del
    proceso en marcha hace que el frontend y el overlay del contenedor muestren
    exactamente las mismas ranuras.
    """
    configured = config().get("emulador", "")
    configured = os.path.abspath(configured) if configured else ""
    running = []
    for pid, _name in _win_procs([]):
        path = _proc_exe(pid)
        if path:
            running.append(path)
    if configured:
        for path in running:
            if os.path.normcase(path) == os.path.normcase(configured):
                return path
    if running:
        return running[0]
    return configured if configured and os.path.isfile(configured) else ""


def _proc_stats(pid):
    """Tiempo de CPU acumulado (s) y memoria residente (MB) de un proceso."""
    import ctypes
    from ctypes import wintypes as wt

    class PMC(ctypes.Structure):
        _fields_ = [("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
                    ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t)]

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    h = 0
    for acc in (0x1000, 0x400):  # QUERY_LIMITED_INFORMATION, QUERY_INFORMATION
        h = k32.OpenProcess(acc, False, pid)
        if h:
            break
    if not h:
        return None
    try:
        c, ex, k, u = (wt.FILETIME() for _ in range(4))
        if not k32.GetProcessTimes(h, ctypes.byref(c), ctypes.byref(ex), ctypes.byref(k), ctypes.byref(u)):
            return None
        ft = lambda f: (f.dwHighDateTime << 32) | f.dwLowDateTime
        cpu = (ft(k) + ft(u)) / 1e7
        pmc = PMC()
        pmc.cb = ctypes.sizeof(pmc)
        ram = None
        if psapi.GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
            ram = pmc.WorkingSetSize / 1048576
        return {"cpu": cpu, "ram": ram}
    finally:
        k32.CloseHandle(h)


def _state_slot_path(slot):
    exe = _emulator_exe()
    if not exe or not os.path.isfile(exe): return None
    return os.path.splitext(os.path.abspath(exe))[0] + f".S{int(slot):02d}"


def api_states():
    slots = []
    for i in range(10):
        p = _state_slot_path(i); exists = bool(p and os.path.isfile(p))
        info = {"slot": i, "occupied": exists}
        if exists:
            try:
                st = os.stat(p); info.update({"modified": int(st.st_mtime), "bytes": st.st_size})
            except OSError: pass
        slots.append(info)
    try:
        expected = os.path.basename(_emulator_exe()).lower()
        running = [pid for pid, name in _win_procs([expected]) if name.lower() == expected]
    except Exception: running = []
    return {"ok": True, "slots": slots, "emulator_running": bool(running), "native_format": "NP2kai Windows .S00–.S09"}


def _np2_main_window():
    if os.name != "nt": return None, "Las operaciones nativas requieren Windows."
    import ctypes
    from ctypes import wintypes as wt
    expected = os.path.basename(_emulator_exe()).lower()
    if not expected: return None, "No hay un emulador configurado."
    procs = {pid for pid, name in _win_procs([expected]) if name.lower() == expected}
    if not procs: return None, "NP2kai no está ejecutándose. Inicia un juego primero."
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    found = []
    enum_cb = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    user32.GetClassNameW.argtypes = [wt.HWND, wt.LPWSTR, ctypes.c_int]
    user32.GetWindowThreadProcessId.argtypes = [wt.HWND, ctypes.POINTER(wt.DWORD)]
    def visit(hwnd, lparam):
        pid = wt.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if pid.value in procs:
            name = ctypes.create_unicode_buffer(256)
            user32.GetClassNameW(hwnd, name, 256)
            if name.value == "NP2-MainWindow":
                found.append(hwnd)
                return False
        return True
    callback = enum_cb(visit)
    user32.EnumWindows(callback, 0)
    if not found:
        # En el contenedor NP2-MainWindow es WS_CHILD del viewport, asi que
        # hay que recorrer tambien las ventanas hija de las de primer nivel.
        tops = []
        enum_top = enum_cb(lambda h, l: (tops.append(h), True)[1])
        user32.EnumWindows(enum_top, 0)
        user32.EnumChildWindows.argtypes = [wt.HWND, enum_cb, wt.LPARAM]
        for top in tops:
            user32.EnumChildWindows(top, callback, 0)
            if found: break
    if not found: return None, "No se encontró la ventana principal de NP2kai."
    return found[0], ""


def _np2_window_copydata(message_id, payload):
    if os.name != "nt": return False, "La comunicación nativa requiere Windows."
    import ctypes
    from ctypes import wintypes as wt
    hwnd, error = _np2_main_window()
    if not hwnd: return False, error
    class COPYDATASTRUCT(ctypes.Structure):
        _fields_ = [("dwData", ctypes.c_size_t), ("cbData", wt.DWORD), ("lpData", ctypes.c_void_p)]
    buffer = ctypes.create_string_buffer(payload)
    cds = COPYDATASTRUCT(int(message_id), len(payload), ctypes.cast(buffer, ctypes.c_void_p))
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    user32.SendMessageTimeoutW.argtypes = [wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM, wt.UINT, wt.UINT, ctypes.POINTER(ctypes.c_size_t)]
    result = ctypes.c_size_t()
    ok = user32.SendMessageTimeoutW(hwnd, 0x004A, 0, ctypes.addressof(cds), 0x0002, 3000, ctypes.byref(result))
    if not ok: return False, "NP2kai no respondió al mensaje del frontend."
    if not result.value: return False, "NP2kai rechazó el mensaje del frontend."
    return True, ""


def _np2_window_command(command_id):
    if os.name != "nt": return False, "Las operaciones nativas requieren Windows."
    import ctypes
    from ctypes import wintypes as wt
    hwnd, error = _np2_main_window()
    if not hwnd: return False, error
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    user32.SendMessageTimeoutW.argtypes = [wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM, wt.UINT, wt.UINT, ctypes.POINTER(ctypes.c_size_t)]
    result = ctypes.c_size_t()
    ok = user32.SendMessageTimeoutW(hwnd, 0x0111, int(command_id), 0, 0x0002, 3000, ctypes.byref(result))
    if not ok: return False, "NP2kai no respondió al comando."
    return True, ""

def api_state_action(action, slot):
    try: slot = int(slot)
    except (TypeError, ValueError): return {"ok": False, "error": "Ranura no válida."}
    if slot < 0 or slot > 9: return {"ok": False, "error": "La ranura debe estar entre 0 y 9."}
    p = _state_slot_path(slot)
    if not p: return {"ok": False, "error": "Configura primero la ruta de NP2kai."}
    if action == "load" and not os.path.isfile(p): return {"ok": False, "error": f"La ranura {slot} está vacía."}
    command_id = 40201 + slot if action == "save" else 40251 + slot
    ok, error = _np2_window_command(command_id)
    if not ok: return {"ok": False, "error": error}
    return {"ok": True, "slot": slot, "action": action, "message": "Comando enviado a NP2kai."}


def api_proc():
    """CPU/RAM del proceso y FPS medidos por el contador D3D9 de Present."""
    if os.name != "nt":
        return {"running": False, "error": "solo Windows"}
    try:
        procs = _win_procs([os.path.basename(_emulator_exe())])
    except Exception as e:
        return {"running": False, "error": str(e)}
    if not procs:
        _NPROC["prev"] = {}
        return {"running": False, "cpu": None, "ram": None, "fps": None, "names": [], "pid": None}
    ahora = time.time()
    prev, nuevo = _NPROC["prev"], {}
    cpus, rams, nombres, medido = 0.0, 0.0, [], True
    for pid, nm in procs:
        st = _proc_stats(pid)
        if not st:
            continue
        nombres.append(nm)
        if st["ram"] is not None:
            rams += st["ram"]
        p = prev.get(pid)
        if p and ahora - p[0] < 0.2:
            nuevo[pid] = p
            if p[2] is None:
                medido = False
            else:
                cpus += p[2]
            continue
        pct = None
        if p:
            pct = max(0.0, (st["cpu"] - p[1]) / (ahora - p[0]) / max(1, os.cpu_count() or 1) * 100)
            cpus += pct
        else:
            medido = False
        nuevo[pid] = (ahora, st["cpu"], pct)
    _NPROC["prev"] = nuevo
    fps = None
    try:
        with open(FPS_STATS_PATH, encoding="utf-8") as f:
            fps_data = json.load(f)
        fps_value = fps_data.get("fps")
        if isinstance(fps_value, (int, float)) and 0 <= fps_value <= 1000:
            fps = float(fps_value)
    except (OSError, ValueError, TypeError):
        pass
    return {"running": bool(nombres), "cpu": round(cpus, 1) if nombres and medido else None,
            "ram": round(rams, 1) if rams else None, "fps": fps, "names": nombres,
            "pid": procs[0][0] if len(procs) == 1 else None}

def _core_audio(pids, volume=None, muted=None):
    """Lee/ajusta las sesiones Core Audio asociadas a uno o varios PID de NP2kai."""
    if os.name != "nt":
        return False, None, "El control directo de audio requiere Windows."
    import ctypes, uuid
    from ctypes import wintypes as wt

    class GUID(ctypes.Structure):
        _fields_ = [("Data1", ctypes.c_uint32), ("Data2", ctypes.c_uint16),
                    ("Data3", ctypes.c_uint16), ("Data4", ctypes.c_ubyte * 8)]

    def guid(s):
        u = uuid.UUID(s)
        g = GUID()
        g.Data1, g.Data2, g.Data3 = u.time_low, u.time_mid, u.time_hi_version
        g.Data4 = (ctypes.c_ubyte * 8)(*u.bytes[8:])
        return g

    def call(p, idx, restype, argtypes, *args):
        a = p.value if isinstance(p, ctypes.c_void_p) else p
        vtbl = ctypes.c_void_p.from_address(a).value
        slot = ctypes.sizeof(ctypes.c_void_p) * idx
        address = ctypes.c_void_p.from_address(vtbl + slot).value
        fn = ctypes.CFUNCTYPE(restype, ctypes.c_void_p, *argtypes)(address)
        return fn(a, *args)

    def failed(hr):
        return int(hr) < 0

    def hr_text(operation, hr):
        return "%s (HRESULT 0x%08X)." % (operation, int(hr) & 0xFFFFFFFF)

    target_pids = {int(pid) for pid in pids}
    if not target_pids:
        return False, None, "No se encontró ningún proceso NP2kai activo."

    HRESULT, F, CV = ctypes.c_long, ctypes.c_float, ctypes.c_void_p
    PI32 = ctypes.c_uint32
    BOOLP = ctypes.POINTER(wt.BOOL)
    IID_MMDEV_ENUM = guid("A95664D2-9614-4F35-A746-DE8DB63617E6")
    IID_SESMGR2 = guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F")
    IID_SESENUM = guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8")
    IID_SESCTL2 = guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D")
    IID_SIMPLEVOL = guid("87CE5498-68D6-44E5-9215-6DA47EF883D8")
    CLSID_MMDEV = guid("BCDE0395-E52F-467C-8E3D-C4579291692E")
    CLSCTX_ALL = 0x17
    RPC_E_CHANGED_MODE = -2147417850

    ole32 = ctypes.WinDLL("ole32", use_last_error=True)
    CoCreateInstance = ole32.CoCreateInstance
    CoCreateInstance.argtypes = [ctypes.POINTER(GUID), CV, ctypes.c_uint32,
                                 ctypes.POINTER(GUID), ctypes.POINTER(CV)]
    CoCreateInstance.restype = HRESULT
    CoInitializeEx = ole32.CoInitializeEx
    CoInitializeEx.argtypes = [CV, ctypes.c_uint32]
    CoInitializeEx.restype = HRESULT
    ole32.CoUninitialize.argtypes = []

    hrc = int(CoInitializeEx(None, 0))
    must_uninit = hrc in (0, 1)
    if hrc < 0 and hrc != RPC_E_CHANGED_MODE:
        return False, None, hr_text("No se pudo inicializar COM", hrc)

    creados = []
    try:
        pEnum = CV()
        hr = CoCreateInstance(ctypes.byref(CLSID_MMDEV), None, CLSCTX_ALL,
                              ctypes.byref(IID_MMDEV_ENUM), ctypes.byref(pEnum))
        if failed(hr) or not pEnum.value:
            return False, None, hr_text("No se pudo crear el enumerador de audio", hr)
        creados.append(pEnum)

        pDevice = CV()
        hr = call(pEnum, 4, HRESULT, [ctypes.c_int, ctypes.c_int, ctypes.POINTER(CV)],
                  0, 0, ctypes.byref(pDevice))
        if failed(hr) or not pDevice.value:
            return False, None, hr_text("No hay dispositivo de reproducción predeterminado", hr)
        creados.append(pDevice)

        pMgr = CV()
        hr = call(pDevice, 3, HRESULT,
                  [ctypes.POINTER(GUID), ctypes.c_uint32, CV, ctypes.POINTER(CV)],
                  ctypes.byref(IID_SESMGR2), CLSCTX_ALL, None, ctypes.byref(pMgr))
        if failed(hr) or not pMgr.value:
            return False, None, hr_text("No se pudo abrir el gestor de sesiones de audio", hr)
        creados.append(pMgr)

        pSesEnum = CV()
        hr = call(pMgr, 5, HRESULT, [ctypes.POINTER(CV)], ctypes.byref(pSesEnum))
        if failed(hr) or not pSesEnum.value:
            return False, None, hr_text("No se pudo enumerar las sesiones de audio", hr)
        creados.append(pSesEnum)

        total = ctypes.c_int()
        hr = call(pSesEnum, 3, HRESULT, [ctypes.POINTER(ctypes.c_int)], ctypes.byref(total))
        if failed(hr):
            return False, None, hr_text("No se pudo leer el número de sesiones", hr)

        aplicadas, ultimo_vol, ultimo_mute = 0, None, None
        matched_pids, errores = set(), []
        for i in range(total.value):
            pCtl = CV()
            hr = call(pSesEnum, 4, HRESULT, [ctypes.c_int, ctypes.POINTER(CV)],
                      i, ctypes.byref(pCtl))
            if failed(hr) or not pCtl.value:
                continue
            creados.append(pCtl)

            pCtl2 = CV()
            hr = call(pCtl, 0, HRESULT, [ctypes.POINTER(GUID), ctypes.POINTER(CV)],
                      ctypes.byref(IID_SESCTL2), ctypes.byref(pCtl2))
            if failed(hr) or not pCtl2.value:
                continue
            creados.append(pCtl2)

            owner = PI32()
            hr = call(pCtl2, 14, HRESULT, [ctypes.POINTER(PI32)], ctypes.byref(owner))
            if failed(hr) or owner.value not in target_pids:
                continue

            pVol = CV()
            hr = call(pCtl, 0, HRESULT, [ctypes.POINTER(GUID), ctypes.POINTER(CV)],
                      ctypes.byref(IID_SIMPLEVOL), ctypes.byref(pVol))
            if failed(hr) or not pVol.value:
                errores.append(hr_text("No se pudo abrir el control de volumen de PID %d" % owner.value, hr))
                continue
            creados.append(pVol)

            if volume is not None:
                hr = call(pVol, 3, HRESULT, [F, CV],
                          F(max(0, min(100, int(volume))) / 100.0), None)
                if failed(hr):
                    errores.append(hr_text("No se pudo establecer el volumen de PID %d" % owner.value, hr))
                    continue
            if muted is not None:
                hr = call(pVol, 5, HRESULT, [wt.BOOL, CV], wt.BOOL(bool(muted)), None)
                if failed(hr):
                    errores.append(hr_text("No se pudo cambiar el silencio de PID %d" % owner.value, hr))
                    continue

            lvl, mu = F(0.0), wt.BOOL()
            hr_vol = call(pVol, 4, HRESULT, [ctypes.POINTER(F)], ctypes.byref(lvl))
            hr_mute = call(pVol, 6, HRESULT, [BOOLP], ctypes.byref(mu))
            if failed(hr_vol) or failed(hr_mute):
                hr_bad = hr_vol if failed(hr_vol) else hr_mute
                errores.append(hr_text("No se pudo verificar el volumen de PID %d" % owner.value, hr_bad))
                continue

            ultimo_vol = max(0, min(100, int(round(lvl.value * 100))))
            ultimo_mute = bool(mu.value)
            matched_pids.add(int(owner.value))
            aplicadas += 1

        if errores:
            return False, None, errores[0]
        if aplicadas == 0:
            return False, None, ("NP2kai todavía no tiene una sesión de audio activa "
                                 "(¿está reproduciendo sonido?).")
        return True, {"volume": ultimo_vol, "muted": ultimo_mute,
                      "sessions": aplicadas, "pids": sorted(matched_pids)}, None
    except Exception as e:
        return False, None, "No se pudo acceder al volumen de NP2kai: " + str(e)
    finally:
        for p in reversed(creados):
            try:
                if p.value:
                    call(p, 2, HRESULT, [])
            except Exception:
                pass
        if must_uninit:
            try:
                ole32.CoUninitialize()
            except Exception:
                pass


def api_audio(data=None):
    """Controla volumen/silencio de NP2kai mediante las sesiones Core Audio de Windows."""
    if os.name != "nt":
        return {"ok": False, "supported": False, "error": "El control directo de audio requiere Windows."}
    try:
        expected = os.path.basename(_emulator_exe()).lower()
        if not expected:
            return {"ok": False, "supported": False, "error": "Configura primero la ruta de NP2kai."}
        procs = [(pid, name) for pid, name in _win_procs([expected]) if name.lower() == expected]
        if not procs:
            return {"ok": False, "supported": True, "running": False, "error": "NP2kai no está ejecutándose."}
        pids = sorted(pid for pid, _ in procs)
        with LOCK:
            db = load(DB_PATH, {})
            settings = db.setdefault("quick_settings", {})
            if isinstance(data, dict):
                if "volume" in data:
                    try:
                        settings["volume"] = max(0, min(100, int(data["volume"])))
                    except (TypeError, ValueError):
                        return {"ok": False, "supported": True, "error": "El volumen debe estar entre 0 y 100."}
                if "muted" in data:
                    settings["muted"] = bool(data["muted"])
                save(DB_PATH, db)
            volume = max(0, min(100, int(settings.get("volume", 100))))
            muted = bool(settings.get("muted", False))
        escribir = isinstance(data, dict) and ("volume" in data or "muted" in data)

        aplicado, ultimo_error = None, None
        for intento in range(3):
            ok, info, error = _core_audio(pids, volume if escribir else None,
                                          muted if escribir else None)
            if ok:
                aplicado = info
                if set(info["pids"]) >= set(pids):
                    break
            else:
                ultimo_error = error
            if intento < 2:
                time.sleep(0.4)

        if aplicado is None:
            return {"ok": False, "supported": True, "running": True,
                    "error": ultimo_error or "No se pudo leer el volumen de NP2kai."}
        faltantes = sorted(set(pids) - set(aplicado["pids"]))
        respuesta = {"ok": True, "supported": True, "running": True,
                     "volume": aplicado["volume"], "muted": aplicado["muted"],
                     "sessions": aplicado["sessions"], "pids": aplicado["pids"]}
        if faltantes:
            respuesta["warning"] = "No se encontró sesión de audio para todos los procesos NP2kai."
            respuesta["missing_pids"] = faltantes
        return respuesta
    except (TypeError, ValueError) as e:
        return {"ok": False, "supported": True, "error": "Valor de volumen no válido: " + str(e)}
    except Exception as e:
        return {"ok": False, "supported": True, "error": "No se pudo controlar el volumen de NP2kai: " + str(e)}

def api_cfg(aj):
    resolution_map = {"320 × 200": 4, "480 × 300": 6, "640 × 400": 8,
                      "800 × 500": 10, "960 × 600": 12, "1280 × 800": 16,
                      "1920 × 1200": 24, "2560 × 1600": 32,
                      "×4": 4, "×6": 6, "×8": 8, "×10": 10,
                      "×12": 12, "×16": 16, "×24": 24, "×32": 32}
    multiple = resolution_map.get(str((aj or {}).get("res", "640 × 400")), 8)
    with LOCK:
        db = load(DB_PATH, {})
        db["ajustes"] = aj
        quick = db.setdefault("quick_settings", {})
        previous_multiple = int(quick.get("multiple", 8))
        quick["multiple"] = multiple
        save(DB_PATH, db)
    if multiple != previous_multiple:
        try:
            write_crt_control({"multiple": multiple})
        except Exception as e:
            return {"ok": False, "error": "Ajuste guardado, pero no se pudo enviar la resolución a NP2kai: " + str(e)}
    return {"ok": True}


def ini_file():
    """Resuelve el INI cuyo nombre corresponde al ejecutable en uso."""
    exe = _emulator_exe()
    if exe:
        exe = os.path.abspath(exe)
        expected = os.path.splitext(exe)[0] + ".ini"
        if os.path.isfile(expected):
            return expected
        # Compatibilidad con instalaciones antiguas que usaban np21.ini.
        legacy = os.path.join(os.path.dirname(exe), "np21.ini")
        if os.path.isfile(legacy):
            return legacy
        return expected
    return os.path.join(BASE, "np21.ini")


def ini_load():
    p = ini_file()
    if not os.path.isfile(p):
        return None, "", "utf-8", b""
    with open(p, "rb") as f:
        raw = f.read()
    if raw.startswith(b"\xff\xfe"):
        bom, encoding, payload = raw[:2], "utf-16-le", raw[2:]
    elif raw.startswith(b"\xfe\xff"):
        bom, encoding, payload = raw[:2], "utf-16-be", raw[2:]
    elif raw.startswith(b"\xef\xbb\xbf"):
        bom, encoding, payload = raw[:3], "utf-8", raw[3:]
    else:
        bom, payload = b"", raw
        # Los INI antiguos de NP2kai pueden usar la página ANSI de Windows.
        # Intentar UTF-8 primero; si falla, conservar la codificación local.
        try:
            payload.decode("utf-8")
            encoding = "utf-8"
        except UnicodeDecodeError:
            encoding = "mbcs" if os.name == "nt" else "cp1252"
    return p, payload.decode(encoding), encoding, bom


def ini_set(txt, pares):
    """Cambia clave=valor sin tocar el resto del ini (orden, secciones y comentarios)."""
    lineas = txt.replace("\r\n", "\n").split("\n")
    for k, v in pares.items():
        kl, hecho = k.lower(), False
        for i, l in enumerate(lineas):
            if "=" in l and l.split("=", 1)[0].strip().lower() == kl:
                lineas[i] = l.split("=", 1)[0].strip() + "=" + str(v)
                hecho = True
        if not hecho:
            for i, l in enumerate(lineas):
                if l.strip().lower() == "[nekoproject21]":
                    lineas.insert(i + 1, k + "=" + str(v))
                    break
    return "\n".join(lineas)


def aplicar_perfil(p):
    """Aplica al INI asociado al ejecutable los ajustes que admite NP2kai."""
    ruta, txt, encoding, bom = ini_load()
    if not ruta:
        # NP2kai puede arrancar sin un INI existente y usar su configuración predeterminada.
        # No se crea un INI vacío ni se presenta su ausencia como incompatibilidad NP21/W.
        return [], []
    pares = {}
    pares["SampleHz"] = "44100" if p.get("aud", True) else "22050"
    fs = str(p.get("fs", "Automático"))
    if fs in ("Automático", "Desactivado"):
        pares["DispSync"], pares["SkpFrame"] = "true", "0"
    else:
        pares["DispSync"], pares["SkpFrame"] = "false", fs
    fil = p.get("fil", "Ninguno")
    pares["skipline"] = "true" if fil == "Scanlines" else "false"
    if fil == "Scanlines":
        pares["skplight"] = "64"
    ign = []
    if fil not in ("Ninguno", "Scanlines"):
        ign.append("filtro " + fil)
    try:
        if not os.path.exists(ruta + ".bak"):
            shutil.copy2(ruta, ruta + ".bak")
        newline = "\r\n" if "\r\n" in txt else "\n"
        with open(ruta, "wb") as f:
            f.write(bom + ini_set(txt, pares).replace("\n", newline).encode(encoding))
    except Exception as e:
        return [], [str(e)]
    return sorted(pares), ign


def api_perfil(gid, cfg):
    key = str(gid)
    with LOCK:
        db = load(DB_PATH, {})
        pf = db.setdefault("perfiles", {})
        if cfg:
            pf[key] = cfg
        else:
            pf.pop(key, None)
        save(DB_PATH, db)
    return {"ok": True}


def api_shader(method, gid="", data=None):
    """Guarda perfiles CRT y publica cambios inmediatos al renderizador NP2kai."""
    global ACTIVE_GAME_ID
    data = data or {}
    if method == "GET":
        with LOCK:
            db = load(DB_PATH, {})
            profiles = db.setdefault("shader_profiles", {"global": {}, "games": {}})
            profiles.setdefault("global", {})
            profiles.setdefault("games", {})
            active = shader_effective_profile(profiles, gid)
            quick = db.get("quick_settings", {})
            if isinstance(quick, dict):
                for key in ("brightness", "contrast"):
                    if key in quick:
                        active[key] = quick[key]
        return {"ok": True, "profiles": profiles, "active": active}

    clean, error = shader_clean(data.get("profile", {}))
    if error:
        return {"ok": False, "error": error}

    if method == "APPLY":
        if not ACTIVE_GAME_ID:
            return {"ok": True, "applied": False, "message": "Inicia un juego desde este lanzador para aplicar el shader."}
        if gid and str(gid) != ACTIVE_GAME_ID:
            return {"ok": True, "applied": False, "message": "El juego seleccionado no es el que está ejecutándose."}
        try:
            with LOCK:
                db = load(DB_PATH, {})
                quick = db.setdefault("quick_settings", {})
                for key in ("brightness", "contrast"):
                    if key in clean:
                        quick[key] = clean[key]
                save(DB_PATH, db)
            write_crt_control(clean)
            return {"ok": True, "applied": True}
        except Exception as e:
            return {"ok": False, "error": "No se pudo enviar el perfil a NP2kai: " + str(e)}

    scope = data.get("scope", "global")
    if scope not in ("global", "game"):
        return {"ok": False, "error": "Ámbito de perfil no válido"}
    if scope == "game" and not gid:
        return {"ok": False, "error": "Falta el identificador del juego"}

    with LOCK:
        db = load(DB_PATH, {})
        profiles = db.setdefault("shader_profiles", {"global": {}, "games": {}})
        profiles.setdefault("global", {})
        profiles.setdefault("games", {})
        if scope == "game":
            profiles["games"][str(gid)] = clean
        else:
            profiles["global"] = clean
        save(DB_PATH, db)
        active_profile = shader_effective_profile(profiles, ACTIVE_GAME_ID) if ACTIVE_GAME_ID else None

    applied = False
    if active_profile is not None:
        try:
            write_crt_control(active_profile)
            applied = True
        except Exception as e:
            return {"ok": False, "error": "Perfil guardado, pero no se pudo enviar a NP2kai: " + str(e)}
    return {"ok": True, "applied": applied}

def pick_folder():
    """Abre el selector nativo de carpetas de Windows delante del frontend."""
    ps = ("Add-Type -AssemblyName System.Windows.Forms;"
          "$owner=New-Object System.Windows.Forms.Form;"
          "$owner.TopMost=$true;"
          "$owner.ShowInTaskbar=$false;"
          "$owner.FormBorderStyle='None';"
          "$owner.Opacity=0;"
          "$owner.StartPosition='CenterScreen';"
          "$owner.Size=New-Object System.Drawing.Size(1,1);"
          "$owner.Show();"
          "$d=New-Object System.Windows.Forms.FolderBrowserDialog;"
          "$d.Description='Elige la carpeta con tus discos PC-98 (.hdi, .fdi, .d88...)';"
          "$d.TopMost=$true;"
          "$result=$d.ShowDialog($owner);"
          "if($result -eq 'OK'){[Console]::Out.Write($d.SelectedPath)};"
          "$owner.Close();$owner.Dispose()")
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-STA", "-Command", ps],
                           capture_output=True, text=True, timeout=600,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        return r.stdout.strip()
    except Exception:
        return ""


def api_folders(path=""):
    """Lista solo subcarpetas para el selector integrado; no modifica la biblioteca."""
    path = (path or "").strip().strip('"')
    try:
        if not path:
            drives = []
            for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
                root = letter + ":\\"
                if os.path.isdir(root):
                    drives.append({"name": root, "path": root})
            return {"ok": True, "path": "", "folders": drives}
        path = os.path.abspath(os.path.expandvars(os.path.expanduser(path)))
        if not os.path.isdir(path):
            return {"ok": False, "error": "La carpeta no existe: " + path}
        folders = []
        try:
            entries = os.listdir(path)
        except PermissionError:
            return {"ok": False, "error": "No hay permisos para leer esta carpeta"}
        for name in entries:
            full = os.path.join(path, name)
            if os.path.isdir(full):
                folders.append({"name": name, "path": os.path.abspath(full)})
        folders.sort(key=lambda x: x["name"].casefold())
        return {"ok": True, "path": path, "folders": folders}
    except Exception as e:
        return {"ok": False, "error": str(e)}


def api_pick_folder():
    """Selecciona una carpeta sin activarla; api_folder la aplica al pulsar Usar."""
    path = pick_folder()
    if not path:
        return {"ok": False, "error": "No se eligio ninguna carpeta"}
    path = os.path.abspath(os.path.expandvars(os.path.expanduser(path)))
    if not os.path.isdir(path):
        return {"ok": False, "error": "Esa carpeta no existe: " + path}
    return {"ok": True, "carpeta": path}


def api_folder(path=""):
    """Cambia la carpeta de juegos: con ruta o abriendo el selector del sistema."""
    path = (path or "").strip().strip('"')
    if not path:
        path = pick_folder()
        if not path:
            return {"ok": False, "error": "No se eligio ninguna carpeta"}
    path = os.path.abspath(os.path.expandvars(os.path.expanduser(path)))
    if not os.path.isdir(path):
        return {"ok": False, "error": "Esa carpeta no existe: " + path}
    with LOCK:
        c = load(CFG_PATH, {})
        c["carpeta_juegos"] = path
        save(CFG_PATH, c)
    return {"ok": True, "carpeta": path, "juegos": len(scan())}


def api_open_folder():
    d = games_dir(config())
    try:
        os.startfile(d)
        return {"ok": True}
    except Exception as e:
        return {"ok": False, "error": str(e)}


UA = "Mozilla/5.0 (X11; PC98Launcher) AppleWebKit/537.36"
SITES = {"myabandonware": ("https://www.myabandonware.com/browse/platform/pc98/", "/game/"),
         "romsfun": ("https://romsfun.com/roms/nec-pc-9801/", "nec-pc-9801")}
CAT = {}
JOB = {"running": False, "done": 0, "total": 0, "found": 0, "imp": 0, "last": ""}
PORT = 8098

# Algunos sitios (MyAbandonware) sirven un certificado caducado: sin esto el
# navegador Python rechaza la conexion y el catalogo sale vacio.
CTX_TLS = ssl.create_default_context()
CTX_TLS_NOVERIFY = ssl.create_default_context()
CTX_TLS_NOVERIFY.check_hostname = False
CTX_TLS_NOVERIFY.verify_mode = ssl.CERT_NONE


def http(url, timeout=12, tries=2):
    rq = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en,ja;q=0.8"})
    last = None
    for attempt in range(tries):
        for ctx in (None, CTX_TLS_NOVERIFY):
            try:
                with urllib.request.urlopen(rq, timeout=timeout, context=ctx) as r:
                    return r.read(12_000_000)
            except urllib.error.HTTPError as e:
                # 403/429: el sitio pide espera; se reintenta una sola vez.
                last = e
                if e.code in (403, 429, 503):
                    time.sleep(1.2 + attempt * 1.5)
                    break
                raise
            except Exception as e:
                last = e
                if ctx is None:
                    continue
                break
    raise last if last else RuntimeError("sin respuesta")


def site_url(site, page=1):
    """URL de un sitio y pagina concreta (ambos usan /page/N/)."""
    base = SITES[site][0]
    return base if page <= 1 else base.rstrip("/") + "/page/%d/" % int(page)


def site_pages(page_html, current=1):
    """Total de paginas leyendo la paginacion propia del sitio."""
    pages = max(1, int(current or 1))
    for m in re.finditer(r'(?:page=|/page/)(\d+)', page_html, re.I):
        pages = max(pages, int(m.group(1)))
    m = re.search(r'name="page"[^>]*max="(\d+)"', page_html) or \
        re.search(r'max="(\d+)"[^>]*name="page"', page_html)
    if m:
        pages = max(pages, int(m.group(1)))
    return pages


def parse_cards(page, base, key, limit=60):
    """Extrae (titulo, enlace, imagen) de cualquier <a href> que contenga <img>."""
    out, seen = [], set()
    for m in re.finditer(r'<a\b[^>]*?href="([^"]+)"[^>]*>(.*?)</a>', page, re.S | re.I):
        href = urljoin(base, html.unescape(m.group(1)))
        im = re.search(r"<img\b[^>]*>", m.group(2), re.I)
        if key not in href or not im or href in seen or href.rstrip("/") == base.rstrip("/"):
            continue
        tag = im.group(0)
        s = re.search(r'data-(?:lazy-)?src="([^"]+)"', tag) or re.search(r'\ssrc="([^"]+)"', tag)
        if not s or s.group(1).startswith("data:"):
            continue
        a = re.search(r'alt="([^"]*)"', tag)
        t = html.unescape(a.group(1)).strip() if a and a.group(1).strip() else re.sub(r"<[^>]+>|\s+", " ", m.group(2)).strip()
        seen.add(href)
        out.append({"t": t or href.rstrip("/").rsplit("/", 1)[-1], "u": href,
                    "i": urljoin(base, html.unescape(s.group(1))).replace("'", "%27")})
        if len(out) >= limit:
            break
    return out


def api_catalog(site, page=1):
    if site not in SITES:
        return {"items": [], "page": 1, "pages": 1, "error": "Sitio desconocido."}
    try:
        page = max(1, int(page or 1))
    except (TypeError, ValueError):
        page = 1
    key = (site, page)
    hit = CAT.get(key)
    if hit and time.time() - hit[0] < 600:
        return hit[1]
    url, card_key = SITES[site]
    target = site_url(site, page)
    try:
        raw = http(target)
        page_html = raw.decode("utf-8", "ignore") if isinstance(raw, (bytes, bytearray)) else str(raw)
        items = parse_cards(page_html, target, card_key)
        pages = site_pages(page_html, page)
    except Exception as e:
        return {"items": [], "page": page, "pages": 1,
                "error": f"No se pudo leer el sitio ({e})."}
    items = [{"t": html.escape(x["t"]), "u": html.escape(x["u"], quote=True), "i": x["i"]} for x in items]
    payload = {"items": items, "page": page, "pages": max(1, pages), "error": ""}
    if items or page > 1:
        CAT[key] = (time.time(), payload)
    if not items:
        payload = dict(payload, error="No se encontraron juegos en esta pagina (el sitio puede bloquear lectores automaticos).")
    return payload


RUIDO = {"complete", "pack", "collection", "translated", "translation", "traduccion",
         "espanol", "español", "spanish", "castellano", "english", "ingles", "japanese",
         "japones", "jap", "jpn", "jp", "eng", "esp", "es", "usa", "japan", "fan", "patch",
         "parche", "rip", "iso", "bin", "cue", "zip", "disk", "disco", "version", "pc",
         "pc98", "98", "9801", "9821", "hdi", "fdi", "d88", "nhd", "thd", "hdm"}


CJK = "\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff66-\uff9f"


def clean(n):
    """Quita etiquetas de edición del nombre del archivo para buscar el título real."""
    n = unicodedata.normalize("NFKC", n or "")          # ３ -> 3, （） -> ( )
    n = re.sub(r"[\[\(【〔《].*?[\]\)】〕》]", " ", n)
    n = re.sub(r"[_.\-]+", " ", n)
    toks = [t for t in n.split() if t]
    keep = [t for t in toks if t.lower() not in RUIDO]
    return " ".join(keep or toks).strip()


def tokens(s):
    """Palabras latinas y sílabas japonesas (bigramas) para poder comparar títulos en japonés."""
    s = unicodedata.normalize("NFKC", s or "").lower()
    out = set(re.findall(r"[a-z0-9]+", s))
    for run in re.findall("[" + CJK + "]+", s):
        if len(run) == 1:
            out.add(run)
        else:
            out.update(run[i:i + 2] for i in range(len(run) - 1))
    return out


def sim(a, b):
    A = tokens(clean(a))
    B = tokens(b)
    return len(A & B) / len(A) if A else 0


def parecido(a, b):
    """Cuánto del nombre buscado aparece en el título. Con una sola palabra exige que el título sea corto."""
    A = tokens(clean(a))
    B = tokens(b)
    if not A or not B:
        return 0.0
    inter = len(A & B)
    cob = inter / len(A)
    if len(A) == 1:
        return min(cob, inter / len(B))
    return cob


def score(nombre, it):
    """Probabilidad de que el resultado sea el juego buscado (usa la consulta que lo encontró)."""
    return max(parecido(nombre, it["t"]), parecido(it["q"], it["t"]) if it.get("q") else 0.0)


def orden(nombre, it):
    """Mejor primero: el arte de caja de LaunchBox manda, luego el parecido del título."""
    return (1 if it.get("s") == "LaunchBox" else 0, score(nombre, it))


TAIL = {"for", "windows", "win", "version", "ver", "edition", "download", "free", "plus", "cd"}
ROMANOS = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]


def romanizar(t):
    """Variantes latinas de un título ajeno: '…Lakers 3' -> ['…Lakers III', '…Lakers 3']."""
    t = re.sub(r"[\[\(【〔《].*?[\]\)】〕》]", " ", unicodedata.normalize("NFKC", t or ""))
    ws = [w for w in re.findall(r"[A-Za-z0-9][A-Za-z0-9'&!+\-]*", t) if w.lower() not in RUIDO]
    while ws and ws[-1].lower() in TAIL:
        ws.pop()
    if not ws or not re.search(r"[A-Za-z]{3}", " ".join(ws)):
        return []
    q = " ".join(ws)
    out = [q]
    if len(ws) >= 3 and ws[-1].isdigit() and 1 <= int(ws[-1]) <= 10:
        out.insert(0, " ".join(ws[:-1] + [ROMANOS[int(ws[-1])]]))
    return out


LBCACHE = {}


def lb_box(h):
    """Arte de caja frontal más grande del payload Nuxt del detalle de LaunchBox."""
    i = h.find("__NUXT_DATA__")
    if i < 0:
        return ""
    j = h.find(">", i) + 1
    k = h.find("</script>", j)
    if k < j:
        return ""
    data = html.unescape(h[j:k])
    best, area = "", 0
    for m in re.finditer(r'"Box - Front"', data):
        frag = data[m.end():m.end() + 400]
        f = re.search(r'"([0-9a-f\-]{36}\.(?:jpg|jpeg|png))"', frag)
        if not f:
            continue
        nums = re.findall(r"\b(\d+)\b", frag[f.end():f.end() + 40])
        a = int(nums[1]) * int(nums[2]) if len(nums) >= 3 else 0
        if a >= area:
            best, area = f.group(1), a
    return "https://images.launchbox-app.com//" + best if best else ""


def launchbox(q, paginas=2):
    """Carátulas de caja reales de LaunchBox Games Database (solo entiende títulos latinos)."""
    hit = LBCACHE.get(q)
    if hit and time.time() - hit[0] < 3600:
        return list(hit[1])
    url = "https://gamesdb.launchbox-app.com/games/results/" + quote(q) + "?searchText=" + quote(q)
    page = http(url).decode("utf-8", "ignore")
    ids, vistos = [], set()
    for i, s in re.findall(r'/games/details/([0-9]+)-([a-z0-9\-]+)', page):
        if i not in vistos:
            vistos.add(i)
            ids.append(i + "-" + s)
        if len(ids) >= paginas:
            break
    out = []
    for aid in ids:
        try:
            h = http("https://gamesdb.launchbox-app.com/games/details/" + aid).decode("utf-8", "ignore")
        except Exception:
            continue
        t = re.search(r"<title>([^<]+)</title>", h)
        t = html.unescape(t.group(1)).replace(" - LaunchBox Games Database", "").strip() if t else ""
        box = lb_box(h)
        if box:
            out.append({"u": box, "s": "LaunchBox", "t": t or aid})
    LBCACHE[q] = (time.time(), out)
    return list(out)


def wiki(lang, q):
    url = f"https://{lang}.wikipedia.org/w/api.php?" + urlencode({
        "action": "query", "format": "json", "generator": "search", "gsrsearch": q, "gsrlimit": 5,
        "prop": "pageimages", "piprop": "thumbnail", "pithumbsize": 500})
    pages = json.loads(http(url)).get("query", {}).get("pages", {}).values()
    return [{"u": p["thumbnail"]["source"], "s": "Wikipedia " + lang, "t": p["title"]}
            for p in sorted(pages, key=lambda p: p.get("index", 99)) if "thumbnail" in p]


def mabw(q):
    base = "https://www.myabandonware.com/"
    page = http(base + "search/q/" + quote(q)).decode("utf-8", "ignore")
    return [{"u": c["i"], "s": "MyAbandonware", "t": c["t"]} for c in parse_cards(page, base, "/game/", 5)]


def archive(q):
    url = "https://archive.org/advancedsearch.php?" + urlencode({
        "q": f"title:({q}) AND mediatype:(software OR texts OR image)", "fl[]": ["identifier", "title"],
        "rows": 5, "output": "json"}, doseq=True)
    docs = json.loads(http(url)).get("response", {}).get("docs", [])
    return [{"u": "https://archive.org/services/img/" + d["identifier"], "s": "Internet Archive",
             "t": d["title"][0] if isinstance(d.get("title"), list) else d.get("title", "")} for d in docs]


def search_covers(g):
    """Busca por el nombre limpio y, si no hay nada bueno, por sus primeras palabras."""
    base = clean(g["n"])
    toks = base.split()
    variantes = [base]
    if len(toks) > 3:
        variantes.append(" ".join(toks[:3]))
    if len(toks) > 2:
        variantes.append(" ".join(toks[:2]))
    out, vistos = [], set()

    def push(items):
        for it in items:
            if it["u"] not in vistos:
                vistos.add(it["u"])
                out.append(it)

    for q in variantes:
        if not q:
            continue
        for fn, a in ((wiki, ("en", q + " PC-98")), (wiki, ("ja", q)), (mabw, (q,)), (archive, (q,))):
            try:
                items = fn(*a)
            except Exception:
                items = []
            push(items)
        if any(parecido(base, x["t"]) >= 0.6 for x in out):
            break

    # LaunchBox solo entiende títulos latinos: se prueba el nombre propio y, si el
    # nombre es japonés, uno romanizado sacado de los títulos que aparecieron arriba.
    consultas = [base] if re.search(r"[A-Za-z]{3}", base) else []
    for it in out:
        for q in romanizar(it["t"]):
            if q not in consultas:
                consultas.append(q)
    for q in consultas[:3]:
        try:
            items = launchbox(q)
        except Exception:
            items = []
        for it in items:
            it["q"] = q
        push(items)
        if any(score(base, x) >= 0.6 for x in items):
            break
    return sorted(out, key=lambda x: orden(base, x), reverse=True)


MARCAS = {"8680bb925ed3e9766ba1fe08f676ae17"}  # logo genérico que devuelve Internet Archive


def save_cover(g, data):
    if len(data) > 8_000_000:
        raise ValueError("Imagen demasiado grande")
    ext = (".png" if data[:4] == b"\x89PNG" else ".jpg" if data[:2] == b"\xff\xd8"
           else ".webp" if data[:4] == b"RIFF" and data[8:12] == b"WEBP" else None)
    if not ext:
        raise ValueError("Formato de imagen no valido (usa png, jpg o webp)")
    if hashlib.md5(data).hexdigest() in MARCAS:
        raise ValueError("Esa web no tiene carátula para el juego (devolvió su logo)")
    stem = os.path.splitext(g["path"])[0]
    for e in IMG:
        if os.path.exists(stem + e):
            os.remove(stem + e)
    with open(stem + ext, "wb") as f:
        f.write(data)


def find(gid):
    return next((x for x in scan() if x["id"] == gid), None)


def api_cover_search(gid):
    g = find(gid)
    return {"items": search_covers(g)[:16] if g else []}


def api_cover_set(gid, url):
    g = find(gid)
    if not g or not url.startswith(("http://", "https://")):
        return {"ok": False, "error": "Solicitud no valida"}
    try:
        save_cover(g, http(url))
    except Exception as e:
        return {"ok": False, "error": str(e)}
    con_caratula(gid)
    return {"ok": True}


def api_cover_upload(gid, raw):
    g = find(gid)
    if not g:
        return {"ok": False, "error": "Juego no encontrado"}
    try:
        save_cover(g, raw)
    except Exception as e:
        return {"ok": False, "error": str(e)}
    con_caratula(gid)
    return {"ok": True}


def con_caratula(gid):
    """Un juego con carátula deja de estar en la lista de pendientes."""
    with LOCK:
        db = load(DB_PATH, {})
        s = db.get("sin_caratula", [])
        if gid in s:
            db["sin_caratula"] = [x for x in s if x != gid]
            save(DB_PATH, db)


def api_cover_remove(gid):
    """Borra el archivo de carátula (no el juego) y evita que la búsqueda automática lo reponga."""
    g = find(gid)
    if not g:
        return {"ok": False, "error": "Juego no encontrado"}
    stem = os.path.splitext(g["path"])[0]
    quitados = []
    for e in IMG:
        p = stem + e
        if os.path.exists(p):
            try:
                os.remove(p)
                quitados.append(os.path.basename(p))
            except Exception as ex:
                return {"ok": False, "error": "No se pudo borrar: " + str(ex)}
    COVERS.pop(gid, None)
    with LOCK:
        db = load(DB_PATH, {})
        s = set(db.get("sin_caratula", []))
        s.add(gid)
        db["sin_caratula"] = sorted(s)
        save(DB_PATH, db)
    return {"ok": True, "quitados": quitados}


def cover_job(force):
    if JOB["running"]:
        return
    JOB["running"] = True

    def run():
        db = load(DB_PATH, {})
        skip = set() if force else set(db.get("sin_caratula", []))
        gs = [g for g in scan() if "img" not in g and g["id"] not in skip]
        JOB.update(done=0, total=len(gs), found=0)
        miss = set(db.get("sin_caratula", [])) if not force else set()
        for g in gs:
            try:
                cands = [x for x in search_covers(g) if score(g["n"], x) >= 0.6]
                best = max(cands, key=lambda x: orden(g["n"], x)) if cands else None
                if best:
                    save_cover(g, http(best["u"]))
                    JOB["found"] += 1
                    miss.discard(g["id"])
                else:
                    miss.add(g["id"])
            except Exception:
                miss.add(g["id"])
            JOB["done"] += 1
        with LOCK:
            db = load(DB_PATH, {})
            db["sin_caratula"] = sorted(miss)
            save(DB_PATH, db)
        JOB["running"] = False

    threading.Thread(target=run, daemon=True).start()


def api_import(name, data):
    root = games_dir(config())
    os.makedirs(root, exist_ok=True)
    name = os.path.basename(name)
    ext, added = os.path.splitext(name)[1].lower(), []
    if ext in EXT:
        with open(os.path.join(root, name), "wb") as f:
            f.write(data)
        return {"ok": True, "added": [name]}
    if ext != ".zip":
        return {"ok": False, "error": "Solo .zip o discos (.hdi, .fdi, .d88...). Si es .7z/.lzh, extraelo antes."}
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
    except Exception:
        return {"ok": False, "error": "Zip danado o no valido"}
    if sum(i.file_size for i in z.infolist()) > 600_000_000:
        return {"ok": False, "error": "Zip demasiado grande"}
    sub = os.path.join(root, os.path.splitext(name)[0])
    for i in z.infolist():
        fn, e = os.path.basename(i.filename), os.path.splitext(i.filename)[1].lower()
        if i.is_dir() or not fn or (e not in EXT and e not in IMG):
            continue
        os.makedirs(sub, exist_ok=True)
        with z.open(i) as s, open(os.path.join(sub, fn), "wb") as d:
            shutil.copyfileobj(s, d)
        if e in EXT:
            added.append(fn)
    if not added:
        return {"ok": False, "error": "El zip no contiene discos reconocidos (.hdi, .fdi, .d88...)."}
    return {"ok": True, "added": added}


TMP_EXT = (".crdownload", ".part", ".tmp", ".download", ".opdownload")


def watch(c, t0):
    """Vigila la carpeta de Descargas: importa solos los .zip / discos que termines de bajar."""
    d = c.get("carpeta_descargas") or os.path.join(os.path.expanduser("~"), "Downloads")
    seen, pend = {}, False
    done = set(load(DB_PATH, {}).get("importados", []))
    while True:
        time.sleep(2)
        try:
            names = os.listdir(d)
        except Exception:
            continue
        for fn in names:
            try:
                ext = os.path.splitext(fn)[1].lower()
                full = os.path.join(d, fn)
                if (ext not in EXT and ext != ".zip") or not os.path.isfile(full):
                    continue
                st = os.stat(full)
                sig = f"{fn}|{st.st_size}|{int(st.st_mtime)}"
                if st.st_mtime < t0 or sig in done or st.st_size > 700_000_000:
                    continue
                prev = seen.get(full)
                if not prev or prev[0] != st.st_size:
                    seen[full] = (st.st_size, time.time())
                    continue
                if time.time() - prev[1] < 3:
                    continue
                with open(full, "rb") as f:
                    r = api_import(fn, f.read())
                done.add(sig)
                with LOCK:
                    db = load(DB_PATH, {})
                    db["importados"] = sorted(done)[-500:]
                    save(DB_PATH, db)
                if r.get("ok"):
                    JOB["last"] = ", ".join(r["added"][:2])
                    JOB["imp"] += 1
                    pend = True
            except Exception:
                pass
        if pend and not JOB["running"]:
            cover_job(False)
            pend = False


def page():
    """Si hay un index.html junto al script lo usa (para cambiar de diseño); si no, la interfaz incluida."""
    ext = os.path.join(BASE, "index.html")
    if os.path.isfile(ext):
        with open(ext, "rb") as f:
            return f.read()
    return INDEX_HTML.encode("utf-8")


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype="application/json; charset=utf-8"):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def safe(self):
        ok = (f"127.0.0.1:{PORT}", f"localhost:{PORT}")
        o = self.headers.get("Origin")
        return self.headers.get("Host") in ok and (not o or o in ("http://" + h for h in ok))

    def do_GET(self):
        if not self.safe():
            return self.send(403, {"error": "origen no permitido"})
        u = urlparse(self.path)
        p, q = unquote(u.path), parse_qs(u.query)
        if p in ("/", "/index.html"):
            return self.send(200, page(), "text/html; charset=utf-8")
        if p in OVERLAY_ROUTES:
            filename, content_type = OVERLAY_ROUTES[p]
            overlay_path = os.path.join(BASE, "overlay", filename)
            try:
                with open(overlay_path, "rb") as overlay_file:
                    return self.send(200, overlay_file.read(), content_type)
            except OSError:
                return self.send(404, {"error": "recurso del overlay no encontrado"})
        if p == "/api/games":
            return self.send(200, api_games())
        if p == "/api/gamepath":
            # Texto plano (no JSON) para que el contenedor monte la ruta tal cual.
            path = api_gamepath(q.get("id", [""])[0])
            return self.send(200, path.encode("utf-8"), "text/plain; charset=utf-8")
        if p == "/api/folders":
            return self.send(200, api_folders(q.get("path", [""])[0]))
        if p == "/api/shader":
            return self.send(200, api_shader("GET", q.get("id", [""])[0]))
        if p == "/api/states":
            return self.send(200, api_states())
        if p == "/api/proc":
            return self.send(200, api_proc())
        if p == "/api/audio":
            return self.send(200, api_audio())
        if p == "/api/catalog":
            try:
                page_arg = int(q.get("page", ["1"])[0] or 1)
            except (ValueError, TypeError):
                page_arg = 1
            return self.send(200, api_catalog(q.get("site", [""])[0], page_arg))
        if p == "/api/cover/search":
            return self.send(200, api_cover_search(q.get("id", [""])[0]))
        if p == "/api/cover/progress":
            return self.send(200, dict(JOB))
        if p.startswith("/covers/"):
            cp = COVERS.get(p[8:])
            if cp and os.path.exists(cp):
                ct = "image/" + ("jpeg" if cp.lower().endswith((".jpg", ".jpeg")) else cp.rsplit(".", 1)[1].lower())
                with open(cp, "rb") as f:
                    return self.send(200, f.read(), ct)
        self.send(404, {"error": "no encontrado"})

    def do_POST(self):
        if not self.safe():
            return self.send(403, {"ok": False, "error": "origen no permitido"})
        try:
            u = urlparse(self.path)
            p, q = u.path, parse_qs(u.query)
            raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            if p == "/api/import":
                return self.send(200, api_import(q.get("name", [""])[0], raw))
            if p == "/api/cover/upload":
                return self.send(200, api_cover_upload(q.get("id", [""])[0], raw))
            d = json.loads(raw or b"{}")
            if p == "/api/play":
                return self.send(200, api_play(d.get("id", "")))
            if p == "/api/played":
                return self.send(200, api_played(d.get("id", "")))
            if p in ("/api/state/save", "/api/state/load"):
                return self.send(200, api_state_action(p.rsplit("/", 1)[-1], d.get("slot")))
            if p == "/api/fav":
                return self.send(200, api_fav(d.get("id", ""), d.get("fav")))
            if p == "/api/config":
                return self.send(200, api_cfg(d.get("ajustes", {})))
            if p == "/api/audio":
                return self.send(200, api_audio(d))
            if p == "/api/pickfolder":
                return self.send(200, api_pick_folder())
            if p == "/api/folder":
                return self.send(200, api_folder(d.get("path", "")))
            if p == "/api/shader/apply":
                return self.send(200, api_shader("APPLY", d.get("id", ""), d))
            if p == "/api/shader":
                return self.send(200, api_shader("POST", d.get("id", ""), d))
            if p == "/api/perfil":
                return self.send(200, api_perfil(d.get("id", ""), d.get("cfg")))
            if p == "/api/meta":
                return self.send(200, api_meta(d.get("id", ""), d.get("data")))
            if p == "/api/reveal":
                return self.send(200, api_reveal(d.get("id", "")))
            if p == "/api/cover/remove":
                return self.send(200, api_cover_remove(d.get("id", "")))
            if p == "/api/openfolder":
                return self.send(200, api_open_folder())
            if p == "/api/cover/set":
                return self.send(200, api_cover_set(d.get("id", ""), d.get("url", "")))
            if p == "/api/cover/all":
                cover_job(True)
                return self.send(200, {"ok": True})
        except Exception as e:
            return self.send(500, {"ok": False, "error": str(e)})
        self.send(404, {"error": "no encontrado"})


def create_local_server(handler, requested_port):
    """Intenta el puerto configurado y busca otro si no puede reservarlo.

    Un puerto ocupado suele producir WinError 10048. WinError 10013 indica
    que Windows denegó el acceso al socket (por ejemplo, por una reserva o
    política); no demuestra por sí solo que otro programa esté escuchando.
    En ambos casos conviene probar otro puerto local disponible.
    """
    candidates = [requested_port] + list(range(requested_port + 1, requested_port + 21))
    last_error = None
    for candidate in candidates:
        try:
            return ThreadingHTTPServer(("127.0.0.1", candidate), handler), candidate
        except OSError as exc:
            last_error = exc
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    return server, int(server.server_address[1])


if __name__ == "__main__":
    c = config()
    requested_port = int(os.environ.get("PC98_PORT") or c.get("puerto", 8098))
    # Python reserva el puerto de forma atómica. No se hace una prueba previa
    # desde Electron porque otro proceso podría ocuparlo entre la prueba y el bind.
    # 10048 = puerto en uso; 10013 = acceso al socket denegado (no implica
    # necesariamente que otro proceso esté escuchando). En ambos casos se prueba otro.
    srv, PORT = create_local_server(H, requested_port)
    if PORT != requested_port:
        print(f"Puerto {requested_port} no disponible; se utilizará {PORT}.")
    # Electron lee esta señal para abrir exactamente el puerto que Python reservó.
    print(f"PC98_PORT_READY={PORT}", flush=True)
    print("Emulador :", c.get("emulador") or "(NO configurado: edita config.json)")
    print("Juegos   :", games_dir(c))
    print(f"Interfaz : http://127.0.0.1:{PORT}  (Ctrl+C para cerrar)")
    if c.get("caratulas_automaticas", True):
        cover_job(False)
    if c.get("vigilar_descargas", True):
        threading.Thread(target=watch, args=(c, time.time()), daemon=True).start()
        print("Vigilando:", c.get("carpeta_descargas") or os.path.join(os.path.expanduser("~"), "Downloads"))
    threading.Timer(0.8, lambda: webbrowser.open(f"http://127.0.0.1:{PORT}")).start() if os.environ.get("PC98_NO_BROWSER") != "1" else None
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
