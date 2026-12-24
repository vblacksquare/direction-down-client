"""Accepts the engine's debugger connection (Godot's windowless --embedded mode insists on one) and discards
what it sends. sink.py <port>; runs until killed."""
import socket
import sys
import threading

server = socket.create_server(("127.0.0.1", int(sys.argv[1])))


def drain(conn):
    try:
        while conn.recv(65536):
            pass
    except OSError:
        pass


while True:
    connection, _ = server.accept()
    threading.Thread(target=drain, args=(connection,), daemon=True).start()
