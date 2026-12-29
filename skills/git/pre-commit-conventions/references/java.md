# Java (Maven) hooks

For Java the build is the gate: Spotless, and Checkstyle or Error Prone if
the project uses them, are plugins in `pom.xml`, `./mvnw verify` fails on a
violation in CI, and Dependabot's `maven` ecosystem bumps them. pre-commit
only runs the formatter so a commit is formatted before it leaves the machine.

```xml
<plugin>
  <groupId>com.diffplug.spotless</groupId>
  <artifactId>spotless-maven-plugin</artifactId>
  <version>3.12.0</version>
  <configuration>
    <java>
      <palantirJavaFormat>
        <version>2.103.0</version>
      </palantirJavaFormat>
      <removeUnusedImports/>
      <importOrder/>
    </java>
  </configuration>
  <executions>
    <execution>
      <goals>
        <goal>check</goal>  <!-- bound to verify: CI fails on unformatted code -->
      </goals>
    </execution>
  </executions>
</plugin>
```

```yaml
  - repo: local
    hooks:
      - id: spotless
        name: spotless apply
        entry: ./mvnw -q -B spotless:apply
        language: system
        files: (\.java|pom\.xml)$
        pass_filenames: false
```

- **palantir-java-format** (4-space indent, 120 columns) reads better on
  lambda-heavy, fluent code than google-java-format's 2 spaces; pick one per
  repo and keep it.
- **The hook runs the wrapper**, so the formatter version is the one in
  `pom.xml`: the IDE plugin (palantir-java-format for IntelliJ) is set to the
  same version.
- The JVM start costs a few seconds per commit that touches Java. That is the
  price of one formatter version; never add a second copy (a native
  formatter binary in mise) to save it.
- Checkstyle, Error Prone, ArchUnit and tests run in `./mvnw verify` in CI,
  not in a hook: they need the whole build.
