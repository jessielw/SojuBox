# SojuBox

SojuBox packages the upstream [soju IRC bouncer](https://soju.im/) with first-run configuration and persistent SQLite storage.

The official image supplies the soju binaries. SojuBox adds a small BusyBox runtime for the POSIX entrypoint because the upstream image is shell-free.

## Install

The examples require Linux containers. The default listener stays on the Docker network.

1. Start with Docker Compose using `docker compose up -d`, or run:

   ```sh
   docker run -d --name soju --restart unless-stopped \
     --tmpfs /run/soju:rw,noexec,nosuid,nodev,uid=99,gid=100,mode=0700,size=1m \
     -v soju-appdata:/config ghcr.io/jessielw/sojubox:latest
   ```

2. Create the first admin using the steps below.
3. Choose native TLS or SWAG before accepting traffic from the internet. For local testing, add `-p 127.0.0.1:6667:6667` when creating the container. Use an SSH tunnel if your client is on another machine.

For a local build, run `docker build -t sojubox:local .` and launch with that image tag. For repeatable deployment, use an immutable GHCR release tag.

## Configuration

| Environment variable | Default | Effect |
| --- | --- | --- |
| `SOJU_HOSTNAME` | `soju.local` | Initial IRC server hostname |
| `SOJU_TITLE` | `Soju` | Initial server title. Supports letters, digits, spaces, periods, underscores and hyphens |
| `SOJU_LISTEN_ADDRESS` | empty | Initial bind address inside the container. Empty listens on all interfaces. Use an unbracketed IPv6 address, IPv4 address, or local hostname |
| `SOJU_IRC_PORT` | `6667` | Initial container listener, from 1024 to 65535 |
| `SOJU_MESSAGE_EXPIRY` | `365d` | Initial history retention in whole days |
| `TZ` | `Etc/UTC` | Runtime IANA timezone, for example `America/New_York` |

The `SOJU_*` settings in the table apply only when creating a config. In Compose, set them in a project `.env` file. Edit `/config/config` and restart to change an existing installation. Use the default bind address with Docker port publishing or SWAG. A container loopback address such as `127.0.0.1` accepts connections only from inside that container.

### Ownership and permissions

SojuBox runs as UID 99 and GID 100 by default. It uses umask `077` because appdata contains account information and IRC history. Files created by the wrapper and daemon are private by default. Existing ownership and modes are kept.

For a custom identity in Compose, set `SOJU_UID` and `SOJU_GID` in `.env`. They set Docker's user and the tmpfs owner together. Replace the default named appdata volume mapping with a bind mount prepared for that identity, or update ownership of your existing dedicated appdata while the service is stopped. For Docker CLI or Unraid Extra Parameters, use `--user UID:GID` and set matching `uid=` and `gid=` in the `--tmpfs` option. Pass the same identity to one-off admin containers.

## Accounts

Initialize the config by starting the container once. Then run:

```sh
docker stop soju
docker run --rm -it --volumes-from soju \
  ghcr.io/jessielw/sojubox:latest sojudb create-user alice -admin
docker start soju
```

Use the exact image tag of your running container and its UID/GID. The password is entered at a hidden terminal prompt. With Compose, stop the service, run `docker compose run --rm soju sojudb create-user alice -admin`, then start it again. Use `sojudb change-password alice` in the same offline flow for resets.

For online status, run `docker exec soju sojuctl -config /config/config user status`. Keep the admin socket directive for Docker's health check. For a custom setup without an admin socket, disable the image's health check.

## TLS

For native TLS, mount the PEM files read-only where soju can read them. Replace the plaintext listener with these directives and publish TCP 6697:

```text
tls /certs/fullchain.pem /certs/privkey.pem
listen ircs://:6697
```

Keep the Unix admin listener. Restart after renewing certificates.

For SWAG, connect both containers to a user-defined Docker bridge with the network alias `soju`. Add the following at top level in SWAG's nginx configuration, or add the inner directives to its existing `stream` block. Point at the certificate covering the IRC hostname, run `nginx -t` inside SWAG, reload, and publish TCP 6697 on SWAG.

```nginx
stream {
    resolver 127.0.0.11 valid=10s ipv6=off;
    server {
        listen 6697 ssl;
        ssl_certificate /config/keys/letsencrypt/fullchain.pem;
        ssl_certificate_key /config/keys/letsencrypt/privkey.pem;
        set $soju_upstream soju:6667;
        proxy_pass $soju_upstream;
        proxy_timeout 1h;
    }
}
```

## Unraid

For a manual install, select Bridge or a shared Docker bridge with SWAG. Add a writable mapping from `/mnt/user/appdata/sojubox` to `/config`. Add the `--tmpfs` option from the CLI example in Extra Parameters. Leave plaintext unpublished by default. For trusted-LAN use, add a TCP mapping targeting container port 6667 and keep that host port off your internet-facing router. Create your initial admin from the Unraid terminal using the account steps above.

## Backup, restore, and migration

Stop soju and back up the entire appdata directory, including `config`, `soju.db`, and any SQLite sidecar files. Restore them together with the original ownership before starting the target container. For migration, copy the original config and state while the old service is stopped, update database paths to the mounted directory, and set `listen unix+admin:///run/soju/admin` for the admin socket. Preserve any custom message-store directories and mounted certificates. Keep a pre-upgrade backup when moving to a new upstream version.

If startup fails, check Docker logs and verify both mount permissions. Generated appdata requires a filesystem that supports hard links. A full disk may require freeing space even after expiry runs, since SQLite can retain freed pages for reuse.

## Publishing

Set the repository Actions variable `PUBLISH_IMAGES` to `true` after checking the image provenance and making the corresponding source and notices available for both the upstream soju image and the BusyBox runtime. After the first push, set the GHCR package visibility to public and test an anonymous pull. The scheduled workflow keeps the last successfully published tag on test failure.
