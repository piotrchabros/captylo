# Captylo sync server

Keeps "Bogactwo słów" (Word variety) the same on your Mac and iPhone. You run it on your own server; it is not part of Captylo Pro and nobody else's Captylo uses it.

**What it can see:** record ids it cannot read, sealed blobs, their sizes and when they arrive. The devices encrypt with a key that never reaches the server, so the texts cannot be read there. If every connected device loses the key, the data on the server is lost for good.

## Install

Needs Python 3.10+ and a reverse proxy with HTTPS (the apps refuse plain http). No packages to install.

1. Make an access code and its hash. The code goes into the app, only the hash onto the server:

   ```bash
   code=$(openssl rand -hex 32); echo "$code"; printf %s "$code" | sha256sum
   ```

2. Copy `sync_server.py` to `/opt/captylo-sync/` and create `/etc/captylo-sync.env` (mode 600):

   ```
   CAPTYLO_SYNC_TOKEN_SHA256=<the hash>
   CAPTYLO_SYNC_DB=/var/lib/captylo-sync/sync.sqlite
   CAPTYLO_SYNC_PORT=8787
   ```

3. `/etc/systemd/system/captylo-sync.service`:

   ```ini
   [Unit]
   Description=Captylo sync
   After=network.target

   [Service]
   ExecStart=/usr/bin/python3 -I /opt/captylo-sync/sync_server.py
   EnvironmentFile=/etc/captylo-sync.env
   DynamicUser=yes
   StateDirectory=captylo-sync
   StateDirectoryMode=0700
   ProtectSystem=strict
   ProtectHome=yes
   PrivateTmp=yes
   NoNewPrivileges=yes
   Restart=on-failure

   [Install]
   WantedBy=multi-user.target
   ```

4. Point a domain at it, for example in Caddy: `sync.example.com { reverse_proxy 127.0.0.1:8787 }`. The service itself listens on 127.0.0.1 only.
5. `curl https://sync.example.com/health` answers `{"ok": true}`.
6. On the Mac: Bogactwo słów > Wspólne słowa, enter the address and the access code. Then "Połącz iPhone'a" and scan the code with the iPhone's camera.

Tests: `cd selfhost && python3 -m unittest`.
