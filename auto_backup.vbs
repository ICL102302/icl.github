' Runs auto_backup_launcher.ps1 (in the same folder as this file) from Task Scheduler without showing a window.
folder = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & folder & "\auto_backup_launcher.ps1""", 0, False
