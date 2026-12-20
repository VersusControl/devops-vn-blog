# Why your Docker image is bigger than it needs to be

Example code for the article
[Why Your Docker Image Is Much Bigger Than It Needs to Be](https://devopsvn.tech/docker-image-too-big/).

One small FastAPI app, built five ways. Each step fixes one cause of a big image, and
`build-all.sh` prints the size of each result and checks that the app still answers.

Tested on 2026-12-20 with Docker Engine 27.4.0 on arm64 (Apple Silicon). Sizes are the
uncompressed sizes that `docker image inspect` reports; on amd64 they differ by a few MB.

| File | Purpose |
| --- | --- |
| `app/main.py`, `requirements.txt` | The app: two endpoints, FastAPI and Uvicorn, every package pinned |
| `make-local-files.sh` | Creates `data/db-dump.sql` (120 MB) and `logs/app.log` (30 MB), the kind of files a project folder collects on a laptop. Ignored by Git |
| `Dockerfile.1-naive` | `python:3.13-trixie`, `COPY . .`, `pip install` |
| `Dockerfile.2-delete-later` | Step 1 plus `RUN rm -rf data logs /root/.cache/pip` |
| `Dockerfile.3-ignore` (+ `.dockerignore`) | Keeps junk out of the build context, `pip install --no-cache-dir` |
| `Dockerfile.4-slim` (+ `.dockerignore`) | Step 3 on `python:3.13-slim-trixie` |
| `Dockerfile.5-distroless` (+ `.dockerignore`) | Installs in a build stage, runs on `gcr.io/distroless/python3-debian13:nonroot` |
| `build-all.sh` | Builds all five, checks `/health`, prints the sizes |
| `clean.sh` | Removes the images and the generated files |

BuildKit uses `Dockerfile.<name>.dockerignore` when it exists next to `Dockerfile.<name>`, so
steps 1 and 2 build without an ignore file and steps 3 to 5 build with one.

```sh
./build-all.sh
```

```text
IMAGE                  SIZE  HEALTH
1-naive             1315 MB  {"status":"ok"}
2-delete-later      1315 MB  {"status":"ok"}
3-ignore            1151 MB  {"status":"ok"}
4-slim               168 MB  {"status":"ok"}
5-distroless          88 MB  {"status":"ok"}
```

See where the size of one image comes from:

```sh
docker history imgsize:2-delete-later
```

Clean up:

```sh
./clean.sh
```
