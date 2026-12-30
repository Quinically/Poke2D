// Build with CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o Play launcher.go
package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"syscall"
)

func main() {
	if err := launch(); err != nil {
		fmt.Fprintln(os.Stderr, "Poke2D:", err)
		os.Exit(1)
	}
}

func launch() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	root := filepath.Join(filepath.Dir(exe), "Game")
	node := filepath.Join(root, "node")
	play := filepath.Join(root, "tools", "play.mjs")
	game := filepath.Join(root, "Poke2D")
	for _, file := range []string{node, play, game, game + ".pck"} {
		if _, err := os.Stat(file); err != nil {
			return fmt.Errorf("extract the entire package before playing: %w", err)
		}
	}

	state := os.Getenv("XDG_STATE_HOME")
	if !filepath.IsAbs(state) {
		home, err := os.UserHomeDir()
		if err != nil {
			return err
		}
		state = filepath.Join(home, ".local", "state")
	}
	state = filepath.Join(state, "Poke2D")
	if err := os.MkdirAll(state, 0700); err != nil {
		return err
	}

	// Leave the descriptor open across exec so Node holds the lock while the game runs.
	lock, err := syscall.Open(filepath.Join(state, "play.lock"), syscall.O_CREAT|syscall.O_RDWR, 0600)
	if err != nil {
		return err
	}
	defer syscall.Close(lock)
	if err := syscall.Flock(lock, syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		if errors.Is(err, syscall.EWOULDBLOCK) {
			fmt.Fprintln(os.Stderr, "Poke2D is already running.")
			return nil
		}
		return fmt.Errorf("lock launcher: %w", err)
	}

	if err := os.Chdir(root); err != nil {
		return err
	}
	if err := os.Setenv("GODOT_BIN", game); err != nil {
		return err
	}
	if err := os.Setenv("POKE_PORTABLE", "1"); err != nil {
		return err
	}

	logPath := filepath.Join(state, "launch.log")
	if err := redirectOutput(logPath); err != nil {
		fmt.Fprintln(os.Stderr, "Poke2D:", err)
	}
	args := append([]string{node, play}, os.Args[1:]...)
	return syscall.Exec(node, args, os.Environ())
}

func redirectOutput(path string) error {
	log, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0600)
	if err != nil {
		return err
	}
	defer log.Close()
	for _, fd := range []int{syscall.Stdout, syscall.Stderr} {
		if err := syscall.Dup2(int(log.Fd()), fd); err != nil {
			return fmt.Errorf("redirect output to %s: %w", path, err)
		}
	}
	return nil
}
