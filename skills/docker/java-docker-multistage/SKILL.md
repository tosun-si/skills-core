---
name: java-docker-multistage
description: Java-specific extensions to the universal Docker conventions — multi-stage builds with the Maven wrapper and a BuildKit cache for ~/.m2, Eclipse Temurin JDK builder and JRE alpine runtime, Spring Boot layered extraction (jarmode=tools), numeric non-root UID, container-aware JVM flags, optional jlink runtime and AOT cache for startup, and GraalVM native images (mostly-static binary on distroless, Spring AOT, reachability metadata) with the JVM-vs-native decision. Trigger when creating, editing or reviewing a Dockerfile for a Java, Spring Boot or Quarkus app, choosing a JVM base image, building a GraalVM native image, or tuning a Java container for Cloud Run or Kubernetes. For the universal multi-stage and non-root rules this builds on, see docker-image-conventions.
---

# Java Dockerfiles — JVM and GraalVM native

Builds on the universal `docker-image-conventions` skill: multi-stage, non-root,
smallest viable base, `ENTRYPOINT` + `CMD`, `WORKDIR=/usr/local/src/app`. This
skill covers what changes for Java.

Copy the matching asset and replace `<app>`:

| Target | Asset | Runtime image |
|---|---|---|
| JVM (default) | [`assets/Dockerfile`](assets/Dockerfile) | `eclipse-temurin:25-jre-alpine` |
| GraalVM native | [`assets/Dockerfile.native`](assets/Dockerfile.native) | `gcr.io/distroless/base-debian12:nonroot` |
| Both | [`assets/dockerignore`](assets/dockerignore) → `.dockerignore` | — |

Both assets were built and run on a Spring Boot 4.2 / Java 25 app (JVM: started
in 1.3 s; native: 0.09 s, 170 MB image).

## Rules

1. **Maven wrapper in the builder** (`mvnw` + `.mvn/` committed): the build does
   not depend on the Maven of the image. Copy `pom.xml` and the wrapper first,
   `dependency:go-offline`, then `src/`.
2. **BuildKit cache mount for `~/.m2`** (`--mount=type=cache,target=/root/.m2`)
   on every `mvnw` call: dependencies survive a pom change.
3. **Tests run in CI**, not in the image build (`-DskipTests`).
4. **JRE runtime, never a JDK** (`eclipse-temurin:<v>-jre-alpine`); switch to
   `-jre-noble` (Ubuntu, glibc) only when a native library or ICU locales need it.
5. **Layered app** for Spring Boot: extract with
   `java -Djarmode=tools -jar app.jar extract --layers --launcher`, one `COPY`
   per layer (dependencies → loader → snapshots → application). A code change
   then pushes a layer of a few hundred KB instead of the whole fat jar.
6. **Numeric non-root user** (`USER 10001:10001`): Kubernetes
   `runAsNonRoot` can only verify a numeric UID.
7. **Container-aware JVM flags** in the `ENTRYPOINT`:
   `-XX:MaxRAMPercentage=75.0` (the default 25 % wastes the container's
   memory) and `-XX:+ExitOnOutOfMemoryError` (let the platform restart a broken
   JVM). Extra flags at deploy time go through `JDK_JAVA_OPTIONS`.
8. **LTS only**: Java 25 (or 21). Pin the major in an `ARG JAVA_VERSION`.

Don't: `-Djava.security.egd=file:/dev/./urandom` (obsolete since Java 8), `-Xmx`
hard-coded in the image, `apt-get install` of a JDK, `java -jar` on the fat jar
when the layers are available, running as `root`.

## Plain Java (no Spring Boot)

Replace the extract step with a runnable jar and its dependencies:

```dockerfile
RUN --mount=type=cache,target=/root/.m2 ./mvnw -B -q package -DskipTests \
 && ./mvnw -B -q dependency:copy-dependencies -DincludeScope=runtime -DoutputDirectory=/tmp/lib \
 && cp target/<app>.jar /tmp/app.jar
# runtime
COPY --from=builder --chown=10001:10001 /tmp/lib/ ./lib/
COPY --from=builder --chown=10001:10001 /tmp/app.jar ./app.jar
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-XX:+ExitOnOutOfMemoryError", "-cp", "app.jar:lib/*", "com.acme.Main"]
```

## Gradle variant

```dockerfile
COPY gradlew settings.gradle.kts build.gradle.kts ./
COPY gradle ./gradle
RUN --mount=type=cache,target=/root/.gradle ./gradlew --no-daemon dependencies
COPY src ./src
RUN --mount=type=cache,target=/root/.gradle ./gradlew --no-daemon bootJar -x test
```

Disable the plain jar (`tasks.jar { enabled = false }`) so `build/libs/` holds one jar.

## Faster JVM startup (Cloud Run, scale to zero)

Before going native, try the JVM's own startup tools:

- **AOT cache** (Java 25, JEP 483/514/515): a training run records loaded and
  linked classes plus method profiles, the next starts reuse them (~20 % faster
  on a minimal Spring Boot 4 app, more on larger ones). Train **in the runtime
  stage**, with the JRE that runs the app, **before `USER`** (the app user cannot
  write to the `WORKDIR`):

  ```dockerfile
  RUN java -XX:AOTCacheOutput=app.aot -Dspring.context.exit=onRefresh \
          org.springframework.boot.loader.launch.JarLauncher \
   && test -s app.aot
  USER 10001:10001
  ENTRYPOINT ["java", "-XX:AOTCache=app.aot", "-XX:MaxRAMPercentage=75.0", "-XX:+ExitOnOutOfMemoryError", "org.springframework.boot.loader.launch.JarLauncher"]
  ```

  A failed training only logs an error and exits 0: `test -s` makes it fail the
  build. `spring.context.exit=onRefresh` stops the app once the context is up;
  beans that connect to a cloud service at startup must tolerate the build
  sandbox (no credentials) or be lazy.
- **jlink runtime**: `jdeps --print-module-deps` + `jlink --add-modules …
  --strip-debug --no-man-pages --no-header-files` in the builder, then copy the
  runtime onto `alpine`. Saves ~100 MB; worth it for small non-Spring apps.
  With Spring Boot the module list is long and drifts: stay on the JRE image.
- Cloud Run: enable **CPU boost** at startup; size memory so 75 % covers the heap.

## GraalVM native image

**Choose native when** startup and memory dominate: scale-to-zero services with
cold starts on the request path, CLIs, short jobs. **Stay on the JVM when** the
service runs warm (the JIT reaches higher peak throughput), uses heavy
reflection or dynamic class loading, or when 5–10 minute builds with 6–8 GB of
RAM would slow every pipeline.

What the native asset does:

- Builder `ghcr.io/graalvm/native-image-community:25` with the Maven wrapper and
  the `native` profile of `spring-boot-starter-parent` (`-Pnative native:compile`
  runs Spring AOT, then `native-image`).
- **Mostly-static binary** (`-DbuildArgs=--static-nolibc`, or `<buildArgs>` in
  the pom's `native` profile): everything but glibc is linked in, so no
  `libz.so` copy into the runtime and no `LD_LIBRARY_PATH`. Without it the
  binary fails on distroless with `libz.so.1: cannot open shared object file`.
  The Maven property is `buildArgs` (not `native.buildArgs`).
- Runtime **`gcr.io/distroless/base-debian12:nonroot`** (glibc, CA certificates,
  tzdata, UID 65532, no shell). A fully static musl binary on `scratch` /
  `distroless/static` is possible (`--static --libc=musl`) but needs a musl
  toolchain in the builder; not worth it for a service.

Native rules:

- Reflection, resources, proxies and serialization must be known at build time.
  Spring AOT generates most hints; libraries get theirs from the **GraalVM
  reachability metadata** repository (enabled by default in the plugin). Add
  your own with `@RegisterReflectionForBinding` / `RuntimeHints`, or record them
  with the tracing agent (`-agentlib:native-image-agent`) while running tests.
- Test the native binary in CI (`./mvnw -PnativeTest test`) before releasing it;
  a JVM-green build can still fail natively.
- `-march=compatibility` when the binary must run on older CPUs than the build
  host; the default targets recent x86-64 / ARMv8 features.
- Build per architecture (`linux/amd64` for Cloud Run); native binaries do not
  cross-compile, use a runner of the target arch or buildx with QEMU (slow).
