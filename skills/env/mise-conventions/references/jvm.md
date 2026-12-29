# Java with mise

```toml
[tools]
java = "temurin-25.0.5+8.0.LTS"
```

- **Distribution prefix + exact version**: `temurin-25.0.5+8.0.LTS`, as
  `mise ls-remote java | grep '^temurin-25'` lists it. A bare `25` picks
  whatever distribution mise defaults to, which can change.
- mise sets **`JAVA_HOME`**: Maven, the IDE run configurations that read it
  and the `mvnw` wrapper all use the pinned JDK. No SDKMAN `.sdkmanrc` beside
  it.
- **Maven stays pinned by the wrapper** (`mvnw`, `.mvn/wrapper/maven-wrapper.properties`):
  run `./mvnw`, never a `maven` tool from mise. The wrapper is the pin every
  Dockerfile and CI job already uses (`java-docker-multistage`).
- The JDK of the build image (`eclipse-temurin:25-jdk`) and of `mise.toml` move
  together in one PR.
- Spotless, Checkstyle and the formatter version live in `pom.xml`, not in
  mise (`pre-commit-conventions`, `references/java.md` there).

```toml
[tasks.test]
description = "Run the unit tests"
run = "./mvnw -q test"

[tasks.verify]
description = "Build, test and check formatting like CI"
run = "./mvnw -q verify"
```

IntelliJ: install the mise plugin so the project SDK follows `mise.toml`, or
point the project SDK at `mise where java`.
