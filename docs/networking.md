# Networking checks

Checks run on 28 December 2026 against the deployed system. The virtual machine (`itam`, Ubuntu 24.04) has the address `192.168.252.3`; the client is the Mac that hosts it. Output is shortened.

## 1. Name resolution

| Command (Mac) | Result |
|---|---|
| `dig +short assets.test` | no output |
| `ping -c1 assets.test` | reply from `192.168.252.3` |
| `dig +noall +answer sebgroup.com` | `A 34.120.228.126`, TTL 174 |

`dig` asks a DNS server directly, and no server knows `assets.test`. `ping` uses the system resolver, which also reads `/etc/hosts`, where the name is defined. When a name works in one tool and not in another, this is the first thing to check. The TTL is the number of seconds the answer may stay in a cache.

## 2. Listening ports

`sudo ss -tlnp` on the virtual machine:

| Address | Process | Reachable from outside |
|---|---|---|
| `0.0.0.0:22` | sshd | yes |
| `0.0.0.0:80`, `0.0.0.0:443` | nginx | yes |
| `127.0.0.1:8080` | docker-proxy (API) | no, loopback only |

SQL Server (1433) is not in the list. The port is not published, so only containers on the same Docker network can connect to it.

## 3. Ports seen from the client

```
$ for p in 22 80 443 8080 1433; do nc -zv -w 3 assets.test $p; done
22, 80, 443   succeeded
8080, 1433    Operation timed out
```

The failure is a timeout and not "connection refused" because ufw drops the packets without answering. The kernel log confirms it:

```
[UFW BLOCK] SRC=192.168.252.1 DST=192.168.252.3 DPT=8080
[UFW BLOCK] SRC=192.168.252.1 DST=192.168.252.3 DPT=1433
```

## 4. HTTP to HTTPS

```
$ curl -I http://assets.test
HTTP/1.1 301 Moved Permanently
Location: https://assets.test/
```

## 5. TLS

The connection uses TLS 1.3. The certificate is for `assets.test`, is signed by a local mkcert certificate authority (CA), and is valid until 27 March 2029.

**A certificate error in one client only.** The browser accepted the certificate, but `curl` in the terminal did not:

```
curl: (60) SSL certificate problem: unable to get local issuer certificate
```

The server was not the problem. The terminal was using the `curl` from Anaconda, which has its own list of trusted CAs (`/opt/anaconda3/ssl/cacert.pem`). `mkcert -install` adds the local CA to the macOS trust store, and that file is not part of it.

| Client | Result |
|---|---|
| `/usr/bin/curl` | certificate accepted, `200 OK` |
| `/opt/anaconda3/bin/curl` | error 60 |
| `/opt/anaconda3/bin/curl --cacert "$(mkcert -CAROOT)/rootCA.pem"` | certificate accepted, `200 OK` |

Turning verification off with `curl -k` would have hidden the cause.

## 6. Addresses and routes

| Interface | Address | Purpose |
|---|---|---|
| `eth0` | `192.168.252.3/24` | the virtual machine's network card |
| `docker0` | `172.17.0.1/16` | Docker's default bridge, not used here |
| `br-58e593dc8b79` | `172.18.0.1/16` | bridge for the Compose network |

The default route is `192.168.252.1`, the Mac. Traffic to `172.18.0.0/16` stays on the machine.

## 7. A published Docker port bypasses ufw

ufw allows only 22, 80 and 443. A test container was published on port 8081 in two ways:

| Published as | From the Mac |
|---|---|
| `-p 8081:80` | **connection succeeded** |
| `-p 127.0.0.1:8081:80` | timed out |

ufw filters traffic addressed to the machine itself (the `INPUT` chain). Docker adds a NAT rule that rewrites the destination to the container's address before that point, so the packet is forwarded instead. In the `FORWARD` chain, Docker's rules come before ufw's:

```
-A FORWARD -j DOCKER-USER
-A FORWARD -j DOCKER-FORWARD
-A FORWARD -j ufw-before-logging-forward
```

For this reason the API is published on `127.0.0.1` only and the database is not published at all. An open port in `docker ps` has to be checked from another machine; `ufw status` alone does not show it.
