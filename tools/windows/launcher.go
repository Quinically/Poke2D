// Build with GOOS=windows GOARCH=amd64 go build -ldflags="-H windowsgui" launcher.go
package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"unsafe"
)

func alert(message string) {
	title, _ := syscall.UTF16PtrFromString("Poke2D")
	body, _ := syscall.UTF16PtrFromString(message)
	syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(body)), uintptr(unsafe.Pointer(title)), 0x10)
}

func main() {
	exe, err := os.Executable()
	if err != nil {
		alert(err.Error())
		os.Exit(1)
	}
	root := filepath.Join(filepath.Dir(exe), "Game")
	for _, file := range []string{"node.exe", "tools/play.mjs", "Poke2D.exe", "Poke2D.pck"} {
		if _, err := os.Stat(filepath.Join(root, file)); err != nil {
			alert("Please extract the entire ZIP before playing. Missing Game/" + file)
			os.Exit(1)
		}
	}
	name, _ := syscall.UTF16PtrFromString("Local\\Poke2DGame")
	handle, _, status := syscall.NewLazyDLL("kernel32.dll").NewProc("CreateMutexW").Call(0, 0, uintptr(unsafe.Pointer(name)))
	if status == syscall.ERROR_ALREADY_EXISTS {
		alert("Poke2D is already running.")
		return
	}
	if handle != 0 {
		defer syscall.CloseHandle(syscall.Handle(handle))
	}
	run := exec.Command(filepath.Join(root, "node.exe"), append([]string{"tools/play.mjs"}, os.Args[1:]...)...)
	run.Dir = root
	run.Env = append(os.Environ(), "GODOT_BIN="+filepath.Join(root, "Poke2D.exe"), "POKE_PORTABLE=1")
	run.SysProcAttr = &syscall.SysProcAttr{CreationFlags: 0x08000000} // CREATE_NO_WINDOW for the local server
	logPath := filepath.Join(os.Getenv("LOCALAPPDATA"), "Poke2D", "launch.log")
	os.MkdirAll(filepath.Dir(logPath), 0755)
	if log, err := os.Create(logPath); err == nil {
		defer log.Close()
		run.Stdout, run.Stderr = log, log
	}
	if err := run.Run(); err != nil {
		alert("Unable to run Poke2D. Extract the entire ZIP to a folder and try again.\n\n" + err.Error() + "\nLog: " + logPath)
		os.Exit(1)
	}
}
