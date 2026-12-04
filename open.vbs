' Open the dashboard with no console window.
' Resolves its own folder, so the whole directory is portable.
Dim fso, sh, here
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh  = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
sh.Run "cmd.exe /c """ & here & "\dashboard.bat""", 0, False
