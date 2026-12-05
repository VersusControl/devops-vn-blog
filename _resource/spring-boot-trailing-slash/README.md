# Spring Boot trailing slash (CVE-2026-59414) lab

Example code for the article
[How One Trailing Slash Can Skip Your Spring Boot Security Rule](https://devopsvn.tech/spring-boot-trailing-slash-security/).

One small Spring Boot app, built on 4.0.9 (affected) and 4.0.10 (fixed), with the same security
rule and the same settings. Everything runs in Docker; you don't need Java or Maven installed.

| File | Purpose |
| --- | --- |
| `pom.xml` | Imports Spring Boot's dependency versions, so `-Dboot.version` picks the Boot version. |
| `src/main/java/.../SecurityConfig.java` | Actuator endpoints need `ADMIN`; everything else is public. `--demo.fallback=authenticated` switches to deny-by-default. |
| `src/main/resources/application.properties` | Exposes `health` and `env`, and maps `env` to `env-admin/`, with a trailing slash. Includes a fake secret. |
| `build.sh` | Builds `out/demo-4.0.9.jar` and `out/demo-4.0.10.jar` in a Maven container. |
| `run.sh` | Starts 4.0.9 on port 8091 and 4.0.10 on port 8092. Extra arguments go to both apps. |
| `check.sh` | Calls `/hello`, `/actuator/health`, and `/actuator/env-admin` on both, without logging in. |
| `find-trailing-slash.sh` | Scans a project's `.properties` and `.yml` files for the settings that can trigger the bug. |
| `stop.sh` | Removes both containers. |

```sh
./build.sh
./run.sh && ./check.sh
# 4.0.9:  GET /actuator/env-admin -> 200 (no login)
# 4.0.10: GET /actuator/env-admin -> 401

# Workaround 1: remove the trailing slash
./run.sh --management.endpoints.web.path-mapping.env=env-admin && ./check.sh

# Workaround 2: deny by default
./run.sh --demo.fallback=authenticated && ./check.sh

# Scan your own project
./find-trailing-slash.sh /path/to/your/project

./stop.sh
```

The password in `application.properties` is fake and exists only to show what the endpoint leaks.
