# Improvements over the reference project

Read this when reviewing or refactoring a project shaped like
[world-cup-qatar-java-ddd-cloud-run](https://github.com/tosun-si/world-cup-qatar-java-ddd-cloud-run).
It keeps what works and lists what to change, each with the reason.

## Keep

- **Three layers, ports in `application/port`, one class per use case** with
  `execute()`.
- **Explicit `@Bean` wiring** in `infrastructure/config` and a component scan
  limited to that package: domain and application carry no Spring annotation.
- **`@Profile` configuration classes** to swap a driven adapter (Firestore vs
  AlloyDB) without touching the use cases.
- **`@ConfigurationProperties` records** for typed settings.
- **Records** for the model, Stream API, constructor injection.
- **Use-case tests driven by JSON fixtures** (`<scenario>_input.json` /
  `_expected.json`) and given/when/then names.

## Change

| Seen | Change to | Why |
|---|---|---|
| Vavr `Tuple2` and commons-lang `StringUtils` in `domain` | Records (`record StatLeaders<T>(T value, List<Player> players)`) and `String::isBlank` | The domain stays JDK-only; `_1` / `_2` say nothing. |
| Raw strings in the domain (`"-"`, `"0.0"`, `"75%"`) parsed with `try`/`catch` and `safeInt` / `safeFloat` on nullable `Integer` / `Float` | Parse once in the adapter mapper into typed values (`Goals`, `OptionalDouble`) | Anti-corruption layer: each source has its own dirt, the domain sees one clean shape and no `null`. |
| `Validator.of(this)` in a compact constructor, accumulating into a mutable `ArrayList` | [Veto](https://github.com/tosun-si/veto): a `Check` with `require` on the constructor **parameters**, a `static final Validator` on the raw input in the mapper, one `ValidationException` with every violation and its path (see `validation.md`) | `this` is not assigned yet in a compact constructor; shared mutable state breaks the immutability rule. Veto is the immutable successor of that validator, without dependency. |
| A model (`TeamPlayerStats`) calling a domain-service builder with a mutable `HashMap` | The rule as a pure function: a stream with `groupingBy` / `flatMap`, owned by the domain service or the model | Models never depend on services; no mutable builder in the domain. |
| A 100-line `toTeamPlayerStats` with seven parallel `var x = getPlayersWithMax…` blocks | One generic step `leaders(players, Stat.GOALS)` over an enum of stats, called in a stream | Duplication becomes data; adding a stat is one enum constant. |
| `BigQueryOptions.getDefaultInstance().getService()` and `FirestoreOptions…` inside adapter methods | Clients as `@Bean`s injected in the adapter constructor | One client per app (connection pools, credentials), fakeable, configured in one place. |
| BigQuery insert errors logged and ignored | Throw a runtime exception with the insert errors | A save that silently fails is data loss reported as success. |
| `insertAll` called row by row | One `InsertAllRequest` with every row (or the Storage Write API) | N round trips → 1. |
| Domain records returned as the API JSON | Response records in `infrastructure/web`, mapped from the domain | The public contract does not change when the model is refactored. |
| No error mapping at the web edge | One `@RestControllerAdvice` returning `ProblemDetail` | Consistent errors, no `try`/`catch` in controllers. |
| In-memory adapters in `src/main` | `src/test/.../fake` (or a `local` profile if really used to run locally) | Production code ships only production adapters. |
| Mockito mocks of repositories in use-case tests | In-memory fakes of the ports | State-based, refactor-proof, reusable. |
| `@Autowired` on the only constructor | Nothing | Implicit since Spring 4.3. |
| Java 23 (non-LTS) | Java 25 LTS | Supported base images and toolchains for years. |
| Dockerfile: `java.security.egd` flag, no build cache, root-named user | See `java-docker-multistage` | The flag is obsolete; cache mounts and numeric UIDs are the current baseline. |
| No guard on the dependency rule | ArchUnit `layeredArchitecture()` test | The rule survives the next contributor. |
