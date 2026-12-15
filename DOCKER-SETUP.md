# AltoroJ — Docker Setup Guide

Step-by-step instructions to download, deploy, and verify **AltoroJ 3.2** (a deliberately vulnerable J2EE banking application used for security testing) using Docker Compose — with no local Java, Tomcat, or Gradle installation required.

> **WARNING:** This application contains known, intentional security vulnerabilities. Run it only on an isolated machine you control, and never expose it to untrusted networks.

---

## Overview

| Item | Value |
|---|---|
| Application | AltoroJ 3.2 (J2EE / JSP banking app, "Altoro Mutual") |
| Source | https://github.com/HCL-TECH-SOFTWARE/AltoroJ (branch `AltoroJ-3.2`) |
| Build toolchain | Gradle 6.9.4 + JDK 8 (inside a container — not installed on the host) |
| Runtime | Tomcat 7 / JRE 8 (inside a container) |
| Database | Embedded Apache Derby (auto-initializes on first login) |
| App URL | `http://localhost:9999/` (host port **9999** → container port 8080) |
| Port 8080 on host | Intentionally left free for Burp Suite (`127.0.0.1:8080`) |

The setup uses a **multi-stage Docker build**:

1. Stage 1 (build): a `gradle:6.9.4-jdk8` container compiles the source into `altoromutual.war`.
2. Stage 2 (runtime): the WAR is copied into a `tomcat:7-jre8` container and deployed as the ROOT webapp.

Files this setup depends on (all in the `altoroj` folder):

```
altoroj/
├── Dockerfile            # multi-stage build definition
├── docker-compose.yml    # service, port mapping, DB volume
├── .dockerignore         # files excluded from the build context
├── build.gradle          # upstream Gradle build (unchanged)
├── WebContent/           # upstream JSPs, web.xml, app.properties, lib jars
└── src/                  # upstream Java sources
```

---

## Phase 0 — Prerequisites

You need only Docker on the host machine.

| Requirement | How to check | Expected result |
|---|---|---|
| Docker Engine v20+ | `docker --version` | `Docker version 20.x` or newer |
| Docker Compose v2 | `docker compose version` | `Docker Compose version v2.x` |

> If Compose v1 is installed (`docker-compose` with a hyphen), upgrade to the Compose v2 plugin — see [troubleshooting T1](#t1--docker-compose-command-not-found).

Internet access is required during **build** (Docker Hub + Maven Central). It is **not** required every run — after the first build, the image is cached locally.

---

## Phase 1 — Download the project

**Step 1.1.** Clone this repository into its own lowercase folder:

```bash
git clone https://github.com/racxz/Altoroj.git altoroj
```

> This repository already contains the full AltoroJ 3.2 source plus all Docker files, so no other download is needed. To get the files from the original upstream instead, see the note below.

**Step 1.2.** Move into the folder:

```bash
cd altoroj
```

> **Upstream alternative:** to fetch the plain source from the original project and add the Docker files manually, use `git clone --depth 1 -b AltoroJ-3.2 https://github.com/HCL-TECH-SOFTWARE/AltoroJ.git altoroj` and then create the three Docker files as described in [Appendix A](#appendix-a--docker-files-reference).

**Step 1.3.** Verify the required files exist:

```bash
ls Dockerfile docker-compose.yml .dockerignore build.gradle
```

**Expected result:** all four filenames are listed with no "No such file" error.

---

## Phase 2 — Build and start the application

**Step 2.1.** Build the image and start the container in the background:

```bash
docker compose up -d --build
```

**What happens:** Docker pulls `gradle:6.9.4-jdk8` and `tomcat:7-jre8`, compiles the WAR inside the build stage, and packages the final image as `altoroj:3.2`. The first build takes a few minutes (image downloads + dependency downloads from Maven Central). Later builds are much faster thanks to layer caching.

**Expected result:** the last lines contain something like:

```
Container altoroj  Started
```

**Step 2.2.** Confirm the container is running:

```bash
docker compose ps
```

**Expected result:** a row for `altoroj` with `Status` = `Up ...` and `Ports` = `0.0.0.0:9999->8080/tcp`.

> If the STATUS column shows `Exited`, go to [troubleshooting T3](#t3--container-starts-then-immediately-exits).

**Step 2.3.** Wait for Tomcat to finish deploying the app, then verify the homepage:

```bash
curl -s http://localhost:9999/ | grep -o '<title>[^<]*</title>'
```

**Expected result:**

```
<title>Altoro Mutual</title>
```

---

## Phase 3 — Verify the application works

**Step 3.1.** Log in with the default test user (this also triggers the database creation):

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST \
  -d 'uid=jsmith&passw=demo1234' \
  http://localhost:9999/doLogin
```

**Expected result:** `302` (a redirect to `/bank/main.jsp` — meaning the login succeeded).

> The web form on the homepage uses the same credentials: username `jsmith`, password `demo1234`.

**Step 3.2.** Verify the REST API:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST \
  -H 'Content-Type: application/json' \
  -d '{"username":"jsmith","password":"demo1234"}' \
  http://localhost:9999/api/login
```

**Expected result:** `200`.

**Step 3.3.** Open the app in a browser:

```
http://localhost:9999/
```

**Default credentials:**

| Username | Password |
|---|---|
| `jsmith` | `demo1234` |
| `admin` | `admin` |

All checks passing means the deployment is complete.

---

## Using the application

| URL | Purpose |
|---|---|
| `http://localhost:9999/` | AltoroJ web app (login form on the homepage) |
| `http://localhost:9999/api/` | REST API — also reachable via the "REST API" link in the site footer (Swagger UI) |
| `http://localhost:9999/admin/admin.jsp` | Admin area (login as `admin` / `admin`) |

### Intercepting traffic with Burp Suite

The app is published on host port **9999** precisely so host port **8080** stays free for your Burp proxy.

1. Keep Burp Suite listening on `127.0.0.1:8080` (default).
2. Configure your browser to use proxy `127.0.0.1:8080`.
3. Browse `http://localhost:9999/` — all requests appear in Burp.

To point Burp itself at an upstream proxy, or to change the app's host port, edit the `ports` line in `docker-compose.yml`:

```yaml
    ports:
      - "8180:8080"   # only the LEFT (host) side changes; the container side stays 8080
```

then restart with `docker compose up -d`.

### Data persistence

The embedded Derby database is stored in the named Docker volume `altoroj_altoroj-db`, mounted at `/usr/local/tomcat/altoro-db` inside the container. Accounts, transactions, and any data you create survive container restarts, rebuilds, and `docker compose down`.

### Day-to-day commands

Run these from inside the `altoroj` folder:

| Command | Action |
|---|---|
| `docker compose ps` | Show container status |
| `docker compose logs -f` | Follow Tomcat logs (Ctrl+C to stop following) |
| `docker compose restart` | Restart the app |
| `docker compose stop` | Stop the container (kept, data kept) |
| `docker compose start` | Start a previously stopped container |
| `docker compose down` | Stop and remove the container (data volume is KEPT) |
| `docker compose up -d` | Start again (uses the cached image, no rebuild) |
| `docker compose up -d --build` | Rebuild the image after changing source code or `app.properties` |

### Reset to a fresh state

To wipe all data and re-initialize the database (e.g. after an automated scanner trashed it):

```bash
docker compose down
docker volume rm altoroj_altoroj-db
docker compose up -d
```

Then log in once through the web UI — the first login recreates the database.

### Advanced options (optional)

AltoroJ has opt-in behaviors documented inline in `WebContent/WEB-INF/app.properties`:

- `enableAdminFunctions` — admin operations in the UI (add users, change passwords)
- `advancedStaticPageProcessing` — enables command-injection demos (**dangerous**, keep isolated)
- `enableFeedbackRetention` — stores feedback in the DB (enables stored/persistent XSS demos)
- `specialLink` — points a site link to an arbitrary URL
- `database.reinitializeOnStart` — re-initializes the DB on every Tomcat restart

To enable one, edit `WebContent/WEB-INF/app.properties`, uncomment the line, and rebuild (the file is baked into the WAR):

```bash
docker compose up -d --build
```

---

## Troubleshooting

Each entry follows **Symptom → Cause → Fix**. All commands are run from inside the `altoroj` folder unless stated otherwise.

### T1 — `docker compose` command not found

- **Symptom:** `docker: 'compose' is not a docker command`
- **Cause:** Docker Compose v2 plugin is not installed (or only the legacy `docker-compose` v1 exists).
- **Fix:** Install the Compose v2 plugin per your distribution (Debian/Ubuntu: `sudo apt install docker-compose-plugin`; Fedora: `sudo dnf install docker-compose-plugin`). Verify with `docker compose version`. If you only have v1 (`docker-compose`), you can substitute `docker-compose` for `docker compose` in every command, but upgrading is recommended.

### T2 — Port already in use

- **Symptom:** During `docker compose up` you see `bind: address already in use` for port 9999.
- **Cause:** Another process on the host already listens on 9999.
- **Fix:** Find what holds the port with `ss -tlnp | grep 9999`, stop that process, or pick a different host port: edit `docker-compose.yml`, change `"9999:8080"` to e.g. `"9988:8080"` (host side only), then `docker compose up -d`. Never move the app onto host port 8080 — that port is reserved for Burp Suite.

### T3 — Container starts, then immediately exits

- **Symptom:** `docker compose ps` shows STATUS `Exited` (non-zero).
- **Cause:** Usually a corrupted Derby database in the volume, or an OOM/crash of Tomcat.
- **Fix:** Inspect logs first: `docker compose logs --tail 100`. If you see Derby errors (`Failed to create database 'altoro'`, `SQLException`, `XSDB6`), reset the database volume:

  ```bash
  docker compose down
  docker volume rm altoroj_altoroj-db
  docker compose up -d
  ```

  Log in once to re-initialize a clean database.

### T4 — Login fails with "username or password was not found"

- **Symptom:** Logging in via the homepage fails even with `jsmith` / `demo1234`.
- **Cause:** (a) The database was never initialized (first login must succeed once), (b) the database is corrupted, or (c) a scanner modified/deleted users.
- **Fix:** Check logs for Derby errors: `docker compose logs --tail 100`. If the DB is corrupted or users were destroyed, reset the volume (see T3's fix) and log in again. Note: passwords are matched case-insensitively, so case is not the issue.

### T5 — `curl` returns `000` / connection refused right after start

- **Symptom:** `curl http://localhost:9999/` fails immediately after `docker compose up -d`.
- **Cause:** Tomcat takes a few seconds to finish deploying the WAR.
- **Fix:** Wait ~10 seconds and retry. To wait automatically:

  ```bash
  until curl -s -o /dev/null http://localhost:9999/; do sleep 2; done && echo UP
  ```

### T6 — Build fails downloading dependencies

- **Symptom:** The `gradle war` step in the build fails with `Could not resolve ... dependencies`.
- **Cause:** No internet access to Maven Central from the Docker build (proxy/firewall), or a flaky mirror.
- **Fix:** Check connectivity (`curl -sI https://repo.maven.apache.org/maven2/` should return HTTP 200) and retry `docker compose build --no-cache`. If your network requires a proxy, configure Docker's proxy settings (Docker Desktop settings or `/etc/systemd/system/docker.service.d/http-proxy.conf`).

### T7 — Build fails at the Gradle step with syntax/compilation errors

- **Symptom:** Build fails inside `RUN gradle war` with compile errors.
- **Cause:** The build must use **Gradle ≤ 6.x with JDK 8** — the upstream `build.gradle` uses the legacy `compile`/`archiveName` syntax (removed in Gradle 7) and targets Java 1.7 (unsupported by newer JDKs). If the `Dockerfile` was modified to use newer images, this breaks.
- **Fix:** Restore the original build stage image in the `Dockerfile`: `FROM gradle:6.9.4-jdk8 AS build`. Runtime stage must remain `tomcat:7-jre8` (AltoroJ targets Tomcat 7 / Java 7-8).

### T8 — Changed `app.properties` but behavior didn't change

- **Symptom:** Editing `WebContent/WEB-INF/app.properties` has no effect after restart.
- **Cause:** The file is baked into the WAR at build time; a plain restart reuses the cached image.
- **Fix:** Rebuild: `docker compose up -d --build`.

### T9 — Permission errors creating the Derby database

- **Symptom:** Login fails; logs show `Failed to create database 'altoro'`.
- **Cause:** The container cannot write to the DB directory (rare — normally the named volume handles this).
- **Fix:** Confirm the volume is mounted: `docker compose exec altoroj ls /usr/local/tomcat/altoro-db` should show an `altoro` folder after first successful login. If the `CATALINA_OPTS=-Duser.home=...` line was removed from the `Dockerfile`, restore it and rebuild.

---

## Appendix A — Docker files reference

If your copy of the project is missing the Docker files, create these three files in the repository root (`altoroj/`) so the steps above work as written.

**`Dockerfile`**

```dockerfile
# ---------- Build stage: compile AltoroJ and package the WAR ----------
FROM gradle:6.9.4-jdk8 AS build
WORKDIR /home/gradle/project
COPY --chown=gradle:gradle . .
# Gradle 6 still supports the legacy 'compile'/'archiveName' syntax used by this old build.gradle
RUN gradle war --no-daemon

# ---------- Runtime stage: Tomcat 7 (the version AltoroJ targets) ----------
FROM tomcat:7-jre8

# Remove the default Tomcat apps so AltoroJ is served at /
RUN rm -rf /usr/local/tomcat/webapps/*

# Deploy the WAR as ROOT so the app is reachable at http://localhost:<port>/
COPY --from=build /home/gradle/project/build/libs/altoromutual.war /usr/local/tomcat/webapps/ROOT.war

# Derby database directory (persists via the compose volume)
RUN mkdir -p /usr/local/tomcat/altoro-db
ENV CATALINA_OPTS="-Duser.home=/usr/local/tomcat/altoro-db"

EXPOSE 8080
CMD ["catalina.sh", "run"]
```

**`docker-compose.yml`**

```yaml
services:
  altoroj:
    build:
      context: .
    image: altoroj:3.2
    container_name: altoroj
    # Host port 9999 (8080 is kept free for Burp Suite); container port unchanged
    ports:
      - "9999:8080"
    volumes:
      # Persists the embedded Derby database across restarts
      - altoroj-db:/usr/local/tomcat/altoro-db
    restart: unless-stopped

volumes:
  altoroj-db:
```

**`.dockerignore`**

```
.git
.settings
.classpath
.project
bin
build
```

---

## License

AltoroJ is licensed under the Apache License 2.0 (see `LICENSE-AltoroJ` in this folder). This repository additionally carries its own top-level `LICENSE`.
