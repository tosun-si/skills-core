---
name: java-clean-archi-ddd
description: Clean architecture with DDD tactical patterns for Java services (Spring Boot by default, framework-agnostic core) — domain (aggregates, entities and value objects as records, domain services, invariants in compact constructors, JDK only), application (one *UseCase class per use case with execute, commands and results as records, driven ports), infrastructure (adapters per technology with anti-corruption mappers, web DTOs, exception handler, explicit @Bean wiring and profiles), one-way dependency rule enforced by ArchUnit, in-memory fakes and JSON fixtures in tests. Trigger when initializing a Java service with a rich business domain, adding a use case, aggregate, port or adapter to such a project, reviewing layer boundaries, or refactoring a Spring app toward clean architecture. For a lighter ports-and-adapters layout without DDD use java-hexagonal; for coding style see java-functional-style.
---

# Java clean architecture + DDD

For services whose **business rules are the product**: invariants spanning
several objects, a vocabulary shared with the business, several use cases over
the same model, a long life. For a service that mostly moves data between
systems, `java-hexagonal` is enough.

The shape comes from
[world-cup-qatar-java-ddd-cloud-run](https://github.com/tosun-si/world-cup-qatar-java-ddd-cloud-run),
with the fixes listed in
[references/improvements-over-reference.md](references/improvements-over-reference.md)
— read it when reviewing or refactoring an existing project.

## Layout

```
src/main/java/com/acme/stats/
├── domain/                         # JDK only
│   ├── model/                      # aggregates, entities, value objects (records), enums
│   │   ├── TeamStats.java          # aggregate root
│   │   ├── PlayerStats.java
│   │   └── Goals.java              # value object
│   ├── service/                    # domain services: rules spanning several aggregates
│   │   └── TeamStatsCalculator.java
│   └── exception/
│       └── StatsDomainException.java
├── application/
│   ├── port/                       # driven ports, in domain types
│   │   ├── PlayerStatsRawRepository.java
│   │   └── TeamStatsRepository.java
│   └── usecase/                    # one class per use case
│       ├── ComputeTeamStatsUseCase.java
│       └── GetTeamStatsUseCase.java
└── infrastructure/
    ├── web/                        # controllers, request/response records, exception handler
    ├── firestore/                  # one package per technology: adapter + mapper (+ entities)
    ├── bigquery/
    ├── alloydb/
    └── config/                     # @SpringBootApplication, @Bean wiring, @ConfigurationProperties
src/test/java/com/acme/stats/
├── domain/…                        # pure unit tests
├── application/…                   # use cases with in-memory fakes
├── fake/                           # InMemory*Repository
├── testutils/JsonTestDataLoader.java
└── ArchitectureTest.java
src/test/resources/usecases/<use-case>/<scenario>_{input,expected}.json
```

## Dependency rule

```
infrastructure ──► application ──► domain
```

- `domain` imports the JDK only, plus [Veto](https://github.com/tosun-si/veto) for
  validation (no dependency): no Spring, JPA, Jackson, Vavr, commons-lang, SDK.
- `application` imports `domain` only. No framework annotation either:
  `@Service`, `@Transactional`, `@Component` live in `infrastructure`.
- `infrastructure` implements the ports, owns frameworks and wires everything.

## Domain

```java
public record PlayerStats(TeamName team, PlayerName name, Position position, Goals goals,
                          Assists assists, OptionalDouble savePercentage) {
    public PlayerStats {
        requireNonNull(team, "team");
        requireNonNull(name, "name");
        requireNonNull(position, "position");
        requireNonNull(goals, "goals");
        requireNonNull(assists, "assists");
        requireNonNull(savePercentage, "savePercentage");
    }

    public boolean isGoalkeeper() {
        return position == Position.GOALKEEPER;
    }
}

public record Goals(int value) implements Comparable<Goals> {
    public static final Goals NONE = new Goals(0);

    public Goals {
        if (value < 0) throw new StatsDomainException("goals cannot be negative: " + value);
    }

    public Goals plus(Goals other) { return new Goals(value + other.value); }

    @Override
    public int compareTo(Goals other) { return Integer.compare(value, other.value); }
}

public record TeamStats(TeamName team, List<PlayerStats> players) {   // aggregate root
    public TeamStats {
        requireNonNull(team, "team");
        players = List.copyOf(players);
        if (players.stream().noneMatch(PlayerStats::isGoalkeeper))
            throw new StatsDomainException("team %s has no goalkeeper".formatted(team.value()));
    }

    public Goals totalGoals() {
        return players.stream().map(PlayerStats::goals).reduce(Goals.NONE, Goals::plus);
    }

    public TeamStyle style() {
        return TeamStyle.of(offensiveScore(), defensiveScore());   // rule named and tested in TeamStyle
    }
    // …
}
```

- **Value objects** are single-purpose records validated in the compact
  constructor; **entities** are records with an identity field; the
  **aggregate root** is the only entry to change its children and checks the
  invariants that span them.
- The domain receives **typed, clean data**. Raw formats ("-", `"75%"`, empty
  strings) are parsed by the adapter's mapper — the anti-corruption layer — not
  by the domain with `safeInt`/`try-catch`.
- No `null`: `Optional` / `OptionalDouble` for "not applicable", a sealed type
  when absence carries meaning.
- Domain exceptions extend one `RuntimeException` base and carry the data.
- A **domain service** (`TeamStatsCalculator`) holds a rule that belongs to no
  single aggregate. It is a stateless `final` class with pure methods; a model
  never depends on a service.
- Validation uses Veto (`fr.groupbees:veto`): a `Check` with `require` for the
  invariant of a value object, a `static final Validator` for an input that
  must report **every** error (imports, user input), in the anti-corruption
  mapper. Patterns, batch and HTTP mapping in
  [references/validation.md](references/validation.md).

## Application

```java
public record ComputeTeamStatsCommand(Set<TeamName> teams) {
    public ComputeTeamStatsCommand { teams = Set.copyOf(teams); }
}

public final class ComputeTeamStatsUseCase {

    private final PlayerStatsRawRepository rawRepository;
    private final TeamStatsRepository statsRepository;
    private final TeamStatsCalculator calculator;

    public ComputeTeamStatsUseCase(PlayerStatsRawRepository rawRepository,
                                   TeamStatsRepository statsRepository,
                                   TeamStatsCalculator calculator) {
        this.rawRepository = rawRepository;
        this.statsRepository = statsRepository;
        this.calculator = calculator;
    }

    public List<TeamStats> execute(ComputeTeamStatsCommand command) {
        var players = rawRepository.findByTeams(command.teams());
        var stats = calculator.byTeam(players);
        statsRepository.saveAll(stats);
        return stats;
    }
}
```

- One use case = one class = one public `execute(...)`; name it
  `<Verb><Noun>UseCase`. Inputs and outputs are records (or domain types).
- The use case orchestrates; it contains no business `if`. When it starts
  branching on data, the rule moves to the domain.
- Ports are interfaces in domain types, named after the need
  (`TeamStatsRepository.saveAll`), returning plain values or `Optional`.
- Transactions, security, retries: decorators or annotations on the
  infrastructure side (a `@Transactional` bean wrapping the use case), never in
  `application`.

## Infrastructure

**Driven adapters** — one package per technology, the adapter plus its mapper:

```java
public final class PlayerStatsRawFirestoreAdapter implements PlayerStatsRawRepository {

    private final Firestore firestore;            // injected client
    private final String collection;

    public PlayerStatsRawFirestoreAdapter(Firestore firestore, String collection) {
        this.firestore = firestore;
        this.collection = collection;
    }

    @Override
    public List<PlayerStats> findByTeams(Set<TeamName> teams) {
        var query = firestore.collection(collection)
                .whereIn("nationality", teams.stream().map(TeamName::value).toList())
                .get();
        var snapshot = Try.of(query::get)
                .getOrElseThrow(cause -> new StatsReadException("Firestore read failed: " + collection, cause));
        return snapshot.getDocuments().stream()
                .map(PlayerStatsFirestoreMapper::toDomain)
                .toList();
    }
}
```

- Mappers are `final` classes with static `toDomain` / `toDocument` methods;
  JPA entities and SDK types never leave the adapter package.
- Errors are **thrown**, never logged-and-ignored (a failed BigQuery insert
  must fail the request or the job).

**Web** — request/response records in `infrastructure/web`, mapped from domain
types, so the JSON contract does not move with the model; one
`@RestControllerAdvice` maps domain exceptions to `ProblemDetail`:

```java
@RestControllerAdvice
class ApiExceptionHandler {
    @ExceptionHandler(StatsDomainException.class)
    ProblemDetail onDomainError(StatsDomainException e) {
        return ProblemDetail.forStatusAndDetail(HttpStatus.UNPROCESSABLE_ENTITY, e.getMessage());
    }
}
```

**Wiring** — `@SpringBootApplication(scanBasePackages = "com.acme.stats.infrastructure")`
in `infrastructure/config`, and explicit `@Bean` methods that `new` the domain
services and use cases, so `domain` and `application` stay annotation-free.
Swap adapters with `@Profile("firestore")` / `@Profile("alloydb")`
configuration classes, typed settings with `@ConfigurationProperties` records.
Clients (`Firestore`, `BigQuery`) are beans, built once.

## Tests

- **Domain**: pure unit tests on records and domain services, no Spring.
- **Use cases**: real use case + real domain services + **in-memory fakes** of
  the ports (`src/test/.../fake`). Scenario data as JSON fixtures
  (`usecases/<use-case>/<scenario>_input.json` / `_expected.json`) loaded by a
  `JsonTestDataLoader`, compared with `isEqualTo` on records. Mockito only to
  verify an interaction a fake cannot express.
- **Adapters**: a few integration tests (emulators, Testcontainers), tagged.
- **Web**: `@WebMvcTest` slice with the use case stubbed.
- Naming and AssertJ style: `java-unit-test-given-when-then`.

Layers are enforced with ArchUnit:

```java
@AnalyzeClasses(packages = "com.acme.stats", importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

    @ArchTest
    static final ArchRule layers = layeredArchitecture().consideringOnlyDependenciesInLayers()
            .layer("Domain").definedBy("..domain..")
            .layer("Application").definedBy("..application..")
            .layer("Infrastructure").definedBy("..infrastructure..")
            .whereLayer("Infrastructure").mayNotBeAccessedByAnyLayer()
            .whereLayer("Application").mayOnlyBeAccessedByLayers("Infrastructure")
            .whereLayer("Domain").mayOnlyBeAccessedByLayers("Application", "Infrastructure");

    @ArchTest
    static final ArchRule domainIsPureJava = noClasses().that().resideInAPackage("..domain..")
            .should().dependOnClassesThat().resideOutsideOfPackages("..domain..", "java..", "fr.groupbees.veto..");
}
```

## Don't

- Framework annotations, JPA entities or SDK types in `domain` / `application`.
- Anemic records plus a giant `*Service` holding every rule: put the rule on
  the type that owns the data.
- A model calling a domain service or a builder with mutable state.
- Returning domain aggregates as the public JSON contract of an API you do not
  control the clients of.
- `Tuple2`, `Pair` or `Map.Entry` crossing a method boundary: name it with a record.
- Catching an infrastructure error and returning a default to hide it.
