# syntax=docker/dockerfile:1.7
# JVM image for a Spring Boot app built with the Maven wrapper.
# Replace <app> in the OCI labels; nothing else is project-specific.

ARG JAVA_VERSION=25
ARG APP_DIR=/usr/local/src/app

# ---------- builder: JDK + Maven wrapper ----------
FROM eclipse-temurin:${JAVA_VERSION}-jdk-alpine AS builder
ARG APP_DIR
WORKDIR ${APP_DIR}

# Dependencies first: this layer is reused as long as the pom does not change.
COPY mvnw pom.xml ./
COPY .mvn ./.mvn
RUN --mount=type=cache,target=/root/.m2 ./mvnw -B -q dependency:go-offline

COPY src ./src
# Tests run in CI, not in the image build.
RUN --mount=type=cache,target=/root/.m2 ./mvnw -B -q package -DskipTests \
 && java -Djarmode=tools -jar target/*.jar extract --layers --launcher --destination /tmp/extracted

# ---------- runtime: JRE only, non-root ----------
FROM eclipse-temurin:${JAVA_VERSION}-jre-alpine AS runtime
ARG APP_DIR
ENV APP_DIR=${APP_DIR}
WORKDIR ${APP_DIR}

LABEL org.opencontainers.image.title="<app>" \
      org.opencontainers.image.description="<app> — JVM image"

RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app -s /sbin/nologin app

# One layer per Spring Boot layer, least to most frequently changed.
COPY --from=builder --chown=10001:10001 /tmp/extracted/dependencies/ ./
COPY --from=builder --chown=10001:10001 /tmp/extracted/spring-boot-loader/ ./
COPY --from=builder --chown=10001:10001 /tmp/extracted/snapshot-dependencies/ ./
COPY --from=builder --chown=10001:10001 /tmp/extracted/application/ ./

USER 10001:10001
EXPOSE 8080

ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-XX:+ExitOnOutOfMemoryError", "org.springframework.boot.loader.launch.JarLauncher"]
CMD []
