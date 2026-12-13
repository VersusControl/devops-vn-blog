# Lab image: Git, git-filter-repo, and gitleaks. Everything runs inside the container;
# the "remote" is a bare repository on the container's disk, not GitHub.
FROM zricethezav/gitleaks:v8.30.1 AS gitleaks

FROM alpine:3.22
RUN apk add --no-cache git git-filter-repo bash
COPY --from=gitleaks /usr/bin/gitleaks /usr/local/bin/gitleaks
RUN git config --global user.name "Lab User" \
 && git config --global user.email "lab@example.com" \
 && git config --global init.defaultBranch main \
 && git config --global advice.detachedHead false
WORKDIR /lab
