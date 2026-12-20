---
layout: post
title: "Why Your Docker Image Is Much Bigger Than It Needs to Be"
subtitle: "Measure where the size of an image comes from, then cut a 1.3 GB Python image to 88 MB in four steps, and know what each step costs."
date: 2026-12-20
author: Quan Huynh
tags: [docker, containers, image-optimization, python, devops]
image: /assets/images/posts/docker-image-too-big/cover.svg
---

A Python API with two endpoints and about a dozen lines of code ships as a 1.3 GB Docker image.
Every deploy pulls it, every node stores it, and every security scan reports hundreds of packages
the app never calls. Nobody chose that size on purpose. It comes from a few default choices in a
five-line Dockerfile.

This post builds the same small app five ways. Each step removes one cause of a big image, and
every number below comes from a real build. By the end you will be able to:

- explain where the size of an image comes from, layer by layer;
- find the big layers in any image with `docker history`;
- avoid the trap where deleting files makes nothing smaller;
- choose a base image, and know what you give up with slim and distroless images.

> **Code for this post:** [_resource/docker-image-size](https://github.com/VersusControl/devops-vn-blog/tree/main/_resource/docker-image-size).
> Tested on 2026-12-20 with Docker Engine 27.4.0 on arm64. Sizes are the uncompressed sizes that
> `docker image inspect` reports. On amd64 they differ by a few MB, and a registry stores a
> compressed copy that is smaller.

![Bar chart of image size after each step, to scale: 1,315 MB, still 1,315 MB after deleting files, 1,151 MB with .dockerignore, 168 MB on the slim base (983 MB saved, the biggest cut), 88 MB on distroless](/assets/images/posts/docker-image-too-big/size-ladder.svg)

## Where the Size of an Image Comes From

An image is a stack of *layers*. Each instruction in a Dockerfile that changes files (`COPY`,
`ADD`, and `RUN`) adds one layer that records what changed. The size of the image is the sum of
all its layers, including every layer of the base image in `FROM`.

Two facts follow from that, and most big images come from ignoring one of them:

- **The base image is usually the biggest part.** Your own layers sit on top of everything the
  base image already contains.
- **A layer never shrinks.** A later layer can hide a file, but the earlier layer still holds it,
  and every pull downloads it.

## The App and the Starting Point

The app is a small FastAPI service in `app/main.py`:

```python
from fastapi import FastAPI

app = FastAPI()


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/orders/{order_id}")
def get_order(order_id: int):
    return {"order_id": order_id, "status": "shipped"}
```

`requirements.txt` pins FastAPI 0.168.3, Uvicorn 0.58.0, and their dependencies. The project
folder also holds two things a real laptop collects: a 120 MB local database dump in `data/` and
30 MB of logs in `logs/`. Both are in `.gitignore`, so they never reach Git. They still reach
Docker, as step 1 shows.

To follow along, clone the repository and build all five versions:

```sh
cd _resource/docker-image-size
./build-all.sh
```

The script creates the dump and the logs, builds each Dockerfile, starts a container, calls
`/health`, and prints the size:

```text
IMAGE                  SIZE  HEALTH
1-naive             1315 MB  {"status":"ok"}
2-delete-later      1315 MB  {"status":"ok"}
3-ignore            1151 MB  {"status":"ok"}
4-slim               168 MB  {"status":"ok"}
5-distroless          88 MB  {"status":"ok"}
```

All five run the same app and answer the same way. The rest of this post explains each line.

## Step 1: The Dockerfile Most Projects Start With

```dockerfile
FROM python:3.13-trixie
WORKDIR /app
COPY . .
RUN pip install -r requirements.txt
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

It works, and the image is 1,315 MB. To see where that comes from, list its layers with
`docker history`, which prints one line per layer, newest first:

```sh
docker history imgsize:1-naive
```

```text
SIZE      CREATED BY
0B        CMD ["uvicorn" "app.main:app" "--host" "0.0.0.0" "--port" "8000"]
30.3MB    RUN /bin/sh -c pip install -r requirements.txt # buildkit
157MB     COPY . . # buildkit
0B        WORKDIR /app
...       (the layers of python:3.13-trixie)
```

(The output is shortened. The lines below `WORKDIR` are the base image's own layers. The
`# buildkit` suffix only means BuildKit, Docker's default builder, ran that step.)

The 1,315 MB splits into three parts:

| Part | Size | Why |
|---|---|---|
| `python:3.13-trixie` | 1,127 MB | The base image, before your Dockerfile adds anything |
| `COPY . .` | 157 MB | The whole folder, including the 150 MB dump and logs |
| `pip install` | 30.3 MB | The packages, plus pip's download cache |

Your own app is a few hundred bytes. Almost everything else was either in the base image or
copied by accident.

## Step 2: Deleting Files Doesn't Make the Image Smaller

The obvious fix is to delete the junk after copying it:

```dockerfile
FROM python:3.13-trixie
WORKDIR /app
COPY . .
RUN pip install -r requirements.txt
RUN rm -rf data logs /root/.cache/pip
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

The image is still 1,315 MB. `docker history` shows why:

```text
SIZE      CREATED BY
0B        CMD ["uvicorn" "app.main:app" "--host" "0.0.0.0" "--port" "8000"]
0B        RUN /bin/sh -c rm -rf data logs /root/.cache/pip # buildkit
30.3MB    RUN /bin/sh -c pip install -r requirements.txt # buildkit
157MB     COPY . . # buildkit
0B        WORKDIR /app
```

The `rm` layer is 0 bytes. It only records that the files are deleted, so a running container no
longer sees them. The 157 MB `COPY` layer below it is unchanged, and every `docker pull` still
downloads it.

![The step 2 layer stack: the 0 B rm layer only hides data/ and logs/ from the running container, while the 157 MB COPY layer below is unchanged and every docker pull still downloads it](/assets/images/posts/docker-image-too-big/layers-delete-trap.svg)

This matters for more than size. If the copied folder held a `.env` file or a key, deleting it in
a later step doesn't remove it: anyone who pulls the image can extract the old layer. A file that
must not be in the image must never be copied into a layer in the first place.

## Step 3: Keep Junk Out of the Build Context

When you run `docker build .`, Docker sends the whole folder (the *build context*) to the builder,
and `COPY . .` copies all of it. A `.dockerignore` file lists paths to leave out of the context,
with patterns much like `.gitignore`:

```text
data/
logs/
.git/
__pycache__/
*.pyc
.venv/
Dockerfile.*
```

`data/` and `logs/` are the junk from step 1. `.git/` can be larger than the code itself, and
`Dockerfile.*` keeps the build files out of the image.

> **Note:** Docker doesn't read `.gitignore`. A file that Git ignores still reaches the image
> unless `.dockerignore` excludes it too.

In your own project, put this file next to the Dockerfile as `.dockerignore`. The example
repository holds five Dockerfiles in one folder, so it names the file
`Dockerfile.3-ignore.dockerignore`: BuildKit reads `<Dockerfile name>.dockerignore` when it
exists. That way steps 1 and 2 build without an ignore file.

The Dockerfile changes in two more ways:

```dockerfile
FROM python:3.13-trixie
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app/ app/
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

- `--no-cache-dir` stops pip from keeping its download cache inside the layer. The `pip install`
  layer drops from 30.3 MB to 24.4 MB.
- Copying `requirements.txt` first and the code last is for build speed, not size: when only the
  code changes, Docker reuses the cached `pip install` layer.

The image is now 1,151 MB, 164 MB smaller. That removes all the size that got in by accident.
What remains is mostly the 1,127 MB base image.

## Step 4: Choose a Smaller Base Image

`python:3.13-trixie` is built for convenience: it includes a full Debian system with compilers,
headers, Git, and curl, so `pip install` can build almost any package from source. Count what it
installs:

```sh
docker run --rm python:3.13-trixie sh -c 'dpkg -l | grep -c ^ii'
docker run --rm python:3.13-slim-trixie sh -c 'dpkg -l | grep -c ^ii'
```

```text
469
87
```

The full image has 469 Debian packages, including `gcc`, `g++`, `make`, `git`, and `curl`. The
`-slim` variant has 87 and none of those tools. It is 144 MB instead of 1,127 MB.

Change only the `FROM` line to `python:3.13-slim-trixie`, and the image is 168 MB. That one line
saves 983 MB, more than every other step together.

Slim has one limit. This app's packages ship prebuilt *wheels* (ready-to-install binary
packages), so nothing is compiled. A package without a wheel for your platform needs a compiler,
which slim doesn't have, and `pip install` fails. You don't have to switch back to the full image
for that. Build in one stage and run in another, which is step 5.

## Step 5: Build in One Stage, Run in Another

A *multi-stage build* has more than one `FROM`. Each stage starts clean, and only what you copy
with `COPY --from` reaches the final image. The final stage here is *distroless*: an image from
Google's distroless project that contains Python and the libraries it needs, with no shell and no
package manager.

```dockerfile
FROM python:3.13-slim-trixie AS build
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --target /app/packages -r requirements.txt

FROM gcr.io/distroless/python3-debian13:nonroot
WORKDIR /app
COPY --from=build /app/packages /app/packages
COPY app/ app/
ENV PYTHONPATH=/app/packages
# The image's entrypoint is python3, so the command starts with -m.
CMD ["-m", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

![Multi-stage build: the python:3.13-slim-trixie build stage runs pip install --target /app/packages, and COPY --from=build copies only those 16 MB into a 72.8 MB distroless nonroot image, 88 MB in total; pip, the shell, apt and any compiler stay behind](/assets/images/posts/docker-image-too-big/multi-stage.svg)

- `pip install --target` puts the packages in one folder, so the next stage can copy them in one
  step. `PYTHONPATH` tells Python where to find them.
- The build stage can install a compiler if a package needs one. The compiler never reaches the
  final image.
- The `:nonroot` tag runs the app as user 65532 instead of root.
- Both stages must use the same Python minor version (3.13 here). Compiled wheels such as
  `pydantic_core` are built for one minor version, so packages installed under 3.13 won't load
  under 3.12 or 3.14. That is why the build stage uses `python:3.13-slim-trixie` and the final
  stage uses the Debian 13 distroless image, which also ships Python 3.13.

The image is 88 MB: the 72.8 MB distroless base plus 16 MB of packages.

The packages take 16 MB here but 24.4 MB in step 4, for the same requirements. The difference is
pip itself. Running `pip install` writes about 5 MB of bytecode for pip's own modules (320 `.pyc`
files in `pip/__pycache__`), and in a single-stage build that lands in the same layer. In this
build it stays behind in the build stage, with pip.

## What Each Step Costs

The sizes tell only half the story. Each step changes how you build, debug, and patch the image.

| Step | Size | What you give up |
|---|---|---|
| 1. Naive | 1,315 MB | Nothing to give up, but you pay in pull time, storage, and scanner findings |
| 3. `.dockerignore` | 1,151 MB | Nothing. Always do this |
| 4. Slim | 168 MB | No compiler in the image. Packages without wheels need step 5 |
| 5. Distroless | 88 MB | No shell, no package manager, and Python patches arrive on distroless's schedule |

Step 2 is left out because it changes nothing. Two of the distroless costs need a closer look.

### No Shell to Debug With

`docker exec -it <container> sh` fails, because there is no `sh`:

```text
OCI runtime exec failed: exec failed: unable to start container process: exec: "sh": executable file not found in $PATH: unknown
```

Distroless publishes a `:debug` tag of each image with a BusyBox shell for this. In Kubernetes,
`kubectl debug` adds a temporary container with your own tools to a running Pod, without changing
the image. Add `--target` with the app's container name so the debug container can see the app's
processes:

```sh
kubectl debug -it <pod> --image=busybox --target=<container>
```

### The Python Version Is the One Distroless Ships

On the test day, the distroless image had
Python 3.13.5, while `python:3.13-slim-trixie` had 3.13.18:

```sh
docker run --rm gcr.io/distroless/python3-debian13 -c "import sys; print(sys.version.split()[0])"
docker run --rm python:3.13-slim-trixie python3 --version
```

Distroless takes Python from Debian. Debian fixes security problems in a stable release by
backporting the fix to the version it already ships, not by moving to a new upstream version
([Debian security FAQ](https://www.debian.org/security/faq)). So the number alone doesn't prove
the image is unpatched. It does
mean you can't choose a Python patch release. You get whatever the next distroless rebuild
contains, so rebuild your image often to pick up those fixes.

## Which Step Should You Stop At?

- **Every project:** step 3. A `.dockerignore` and `--no-cache-dir` cost nothing.
- **Most services:** step 4 on a slim base, plus a build stage if a package needs compiling. It
  keeps a shell for debugging and a Python version you choose.
- **Services where image size or attack surface matters most,** such as images pulled by
  thousands of nodes or images that must pass a strict security review: step 5, as long as your
  team is ready to debug without a shell.

## Summary

- Image size is the sum of its layers, and the base image is usually most of it. Measure with
  `docker history` before changing anything.
- Deleting a file in a later step hides it but doesn't remove it from the image. Keep it out of
  the build context instead.
- `.dockerignore` and `pip install --no-cache-dir` removed 164 MB here. The `-slim` base removed
  983 MB more.
- Multi-stage with distroless got the image to 88 MB, at the cost of a shell and control over the
  Python patch release.
- Next step: run `docker history` on your biggest image, and find which layer is your
  `COPY . .`.

## Resources

- [Docker docs: build context and `.dockerignore`](https://docs.docker.com/build/concepts/context/)
- [Docker docs: multi-stage builds](https://docs.docker.com/build/building/multi-stage/)
- [Distroless images on GitHub](https://github.com/GoogleContainerTools/distroless)
- [Kubernetes docs: debugging with an ephemeral container](https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/#ephemeral-container)
- [Python on Docker Hub](https://hub.docker.com/_/python)
- On this blog: [Smaller Docker Images with Multi-Stage Builds](/docker-advanced-02-image-optimization/), the same idea for a Node.js app
