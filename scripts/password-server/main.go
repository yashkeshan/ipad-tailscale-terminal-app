// A test-only SSH server that accepts one password, so that password sign-in can be
// tested without a system account. It never runs commands: it echoes what it is sent.
package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"crypto/subtle"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"os"

	"golang.org/x/crypto/ssh"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:0", "loopback address to listen on")
	flag.Parse()
	password := os.Getenv("TOTOMINAL_TEST_PASSWORD")
	host, _, err := net.SplitHostPort(*addr)
	if err != nil || !net.ParseIP(host).IsLoopback() || password == "" {
		log.Fatal("needs a loopback -addr and TOTOMINAL_TEST_PASSWORD")
	}
	_, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		log.Fatal(err)
	}
	signer, err := ssh.NewSignerFromKey(key)
	if err != nil {
		log.Fatal(err)
	}
	config := &ssh.ServerConfig{
		PasswordCallback: func(_ ssh.ConnMetadata, given []byte) (*ssh.Permissions, error) {
			if subtle.ConstantTimeCompare(given, []byte(password)) == 1 {
				return nil, nil
			}
			return nil, errors.New("wrong password")
		},
	}
	config.AddHostKey(signer)
	listener, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	for {
		conn, err := listener.Accept()
		if err != nil {
			log.Fatal(err)
		}
		go serve(conn, config)
	}
}

func serve(conn net.Conn, config *ssh.ServerConfig) {
	defer conn.Close()
	_, channels, requests, err := ssh.NewServerConn(conn, config)
	if err != nil {
		return
	}
	go ssh.DiscardRequests(requests)
	for newChannel := range channels {
		if newChannel.ChannelType() != "session" {
			_ = newChannel.Reject(ssh.UnknownChannelType, "sessions only")
			continue
		}
		channel, reqs, err := newChannel.Accept()
		if err != nil {
			return
		}
		go func() {
			defer channel.Close()
			for req := range reqs {
				switch req.Type {
				case "pty-req", "window-change":
					_ = req.Reply(true, nil)
				case "shell":
					_ = req.Reply(true, nil)
					go echo(channel)
				default:
					_ = req.Reply(false, nil)
				}
			}
		}()
	}
}

func echo(channel ssh.Channel) {
	fmt.Fprint(channel, "password sign-in ok\r\ntest$ ")
	buffer := make([]byte, 1)
	line := []byte{}
	for {
		if _, err := io.ReadFull(channel, buffer); err != nil {
			return
		}
		switch buffer[0] {
		case '\r':
			fmt.Fprintf(channel, "\r\nyou said: %s\r\ntest$ ", line)
			line = line[:0]
		default:
			line = append(line, buffer[0])
			_, _ = channel.Write(buffer)
		}
	}
}
