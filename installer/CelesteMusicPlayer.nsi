; CelesteMusicPlayer installer script (NSIS 3.12, Modern UI 2, Chinese)
; Build: makensis.exe installer\CelesteMusicPlayer.nsi

; ---------- Metadata ----------
; APP_VERSION / PUBLISH_DIR / OUTFILE / VARIANT 由 tools\package-installers.ps1
; 通过 makensis -D 传入（脚本内不再硬编码路径与版本号，换机器/换版本无需改脚本）。
!define APP_NAME "CelesteMusicPlayer"
!define APP_EXE "celeste_ui.exe"
!define APP_BACKEND_EXE "CelesteMusicPlayer.exe"
!define APP_ICON_REL "Assets\AppIcon.ico"
!define APP_GUID "{F0C207C6-BD8C-4D7A-9127-F1B67F17E65B}"
!define REG_UNINST "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_NAME}"
!define REG_RUN "Software\Microsoft\Windows\CurrentVersion\Run"

!ifndef APP_VERSION
  !error "APP_VERSION 未定义。请用 tools\package-installers.ps1 打包，不要直接手动 makensis。"
!endif
!ifndef PUBLISH_DIR
  !error "PUBLISH_DIR 未定义。请用 tools\package-installers.ps1 打包，不要直接手动 makensis。"
!endif
!ifndef OUTFILE
  !error "OUTFILE 未定义。请用 tools\package-installers.ps1 打包，不要直接手动 makensis。"
!endif
; VARIANT: fd = 框架依赖（默认）/ sc = 自包含。写入 install-variant.txt，
; 应用内更新据此下载对应变体的安装包（见 UpdateChecker.InstalledVariant）。
!ifndef VARIANT
  !define VARIANT "fd"
!endif

Unicode true
; User-level install, no admin needed
RequestExecutionLevel user
Name "${APP_NAME}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP_NAME}"
InstallDirRegKey HKCU "Software\${APP_NAME}" "InstallLocation"
SetCompressor lzma

; ---------- Modern UI 2 ----------
!define MUI_ICON "${__FILEDIR__}\..\CelesteMusicPlayer\Assets\AppIcon.ico"
!define MUI_UNICON "${__FILEDIR__}\..\CelesteMusicPlayer\Assets\AppIcon.ico"
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
; 完成页「立即运行」交给函数控制：正常安装会运行；应用内更新（带 /UPDATE）由更新助手负责重启，避免重复启动。
!define MUI_FINISHPAGE_RUN_FUNCTION "RunAppIfNotUpdate"
!define MUI_FINISHPAGE_RUN_TEXT "立即运行 ${APP_NAME}"
!define MUI_FINISHPAGE_RUN_CHECKED
!insertmacro MUI_PAGE_FINISH

; 完成页勾选「立即运行」时调用：
; 正常安装（命令行无 /UPDATE）直接运行主程序；
; 应用内更新（CelesteUpdater 传入 /UPDATE）由更新助手在装完后负责重启，避免主程序被启动两次。
; 直接在函数里解析命令行，避免自定义 .onInit 与 MUI 多语言初始化冲突。
Function RunAppIfNotUpdate
  ${GetParameters} $R0
  ${GetOptions} $R0 "/UPDATE" $R1
  ; ${GetOptions} 找不到 /UPDATE 时会置错误标志；这里「有错误」= 普通安装，应当运行主程序。
  ${If} ${Errors}
    ExecShell "open" "$INSTDIR\${APP_EXE}"
  ${EndIf}
FunctionEnd

; ---------- Uninstall pages ----------
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!define MUI_FINISHPAGE_TITLE "卸载完成"
!define MUI_FINISHPAGE_TEXT "本程序已从您的电脑卸载。"
!insertmacro MUI_UNPAGE_FINISH

; ---------- Languages ----------
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

; ---------- Branding ----------
;BrandingText "${APP_NAME} ${APP_VERSION}"

; ---------- Install sections (components) ----------
Section "播放器主程序（必需）" SEC_APP
  SectionIn RO

  ; 更新场景：先关闭正在运行的旧版本（Flutter 前端与 C# 后台），释放文件锁，否则覆盖更新会失败
  ExecWait 'taskkill /F /IM ${APP_EXE}'
  ExecWait 'taskkill /F /IM ${APP_BACKEND_EXE}'
  Sleep 1000

  ; 从自包含版转为框架依赖版时，NSIS 的覆盖安装不会删除旧文件。
  ; 残留的 app-local hostfxr.dll 会让 apphost 优先加载本地 hostfxr，
  ; 而不是发现已安装的系统 .NET 运行时，最终误报「You must install or update .NET」。
  !if "${VARIANT}" == "fd"
    Delete "$INSTDIR\hostfxr.dll"
  !endif

  SetOutPath "$INSTDIR"
  SetOverwrite on
  File /r "${PUBLISH_DIR}\*.*"
  WriteUninstaller "$INSTDIR\uninstall.exe"

  ; 写入安装变体标记（fd/sc）。应用内更新读取它来决定下载哪个安装包，
  ; 避免框架依赖版用户下到自包含包（反之亦然）。更新安装时由新安装包覆写。
  FileOpen $0 "$INSTDIR\install-variant.txt" w
  FileWrite $0 "${VARIANT}"
  FileClose $0

  ; Add/Remove Programs (user-level)
  WriteRegStr HKCU "${REG_UNINST}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${REG_UNINST}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${REG_UNINST}" "Publisher" "${APP_NAME}"
  WriteRegStr HKCU "${REG_UNINST}" "DisplayIcon" "$INSTDIR\${APP_ICON_REL}"
  WriteRegStr HKCU "${REG_UNINST}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${REG_UNINST}" "InstallLocation" "$INSTDIR"
  WriteRegDWORD HKCU "${REG_UNINST}" "NoModify" 1
  WriteRegDWORD HKCU "${REG_UNINST}" "NoRepair" 1
  WriteRegStr HKCU "Software\${APP_NAME}" "InstallLocation" "$INSTDIR"
SectionEnd

Section "创建桌面快捷方式" SEC_DESKTOP
  CreateShortCut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_ICON_REL}" 0
SectionEnd

Section "创建开始菜单快捷方式" SEC_STARTMENU
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_ICON_REL}" 0
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\卸载 ${APP_NAME}.lnk" "$INSTDIR\uninstall.exe" "" "$INSTDIR\uninstall.exe" 0
SectionEnd

Section "开机自动启动" SEC_AUTORUN
  WriteRegStr HKCU "${REG_RUN}" "${APP_NAME}" '"$INSTDIR\${APP_EXE}"'
SectionEnd

; ---------- Section descriptions ----------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_APP} "CelesteMusicPlayer 主程序和全部运行文件（必须安装）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_DESKTOP} "在桌面创建启动快捷方式。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_STARTMENU} "在开始菜单创建启动与卸载快捷方式。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_AUTORUN} "登录 Windows 后自动启动 ${APP_NAME}。"
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------- Uninstall ----------
Section "Uninstall"
  ; 卸载前先关闭可能仍在运行的程序，避免文件占用导致残留
  ExecWait 'taskkill /F /IM ${APP_EXE}'
  ExecWait 'taskkill /F /IM ${APP_BACKEND_EXE}'
  Sleep 500

  ; 询问是否删除用户数据（仅在 GUI 交互模式弹出；静默 /S 卸载自动保留数据）
  IfSilent +3
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "是否同时删除用户数据（设置、主题、播放列表、封面与转码缓存、日志）？$\r$\n推荐选择“否”以保留数据。$\r$\n注意：删除后无法恢复。" IDYES del_userdata IDNO keep_userdata

  del_userdata:
    RMDir /r "$LOCALAPPDATA\${APP_NAME}"
    goto after_userdata
  keep_userdata:
  after_userdata:

  ; 删除开机自启
  DeleteRegValue HKCU "${REG_RUN}" "${APP_NAME}"

  ; 删除快捷方式
  Delete "$DESKTOP\${APP_NAME}.lnk"
  RMDir /r "$SMPROGRAMS\${APP_NAME}"

  ; 删除程序文件
  RMDir /r "$INSTDIR"

  ; 删除注册表
  DeleteRegKey HKCU "${REG_UNINST}"
  DeleteRegKey HKCU "Software\${APP_NAME}"
SectionEnd
