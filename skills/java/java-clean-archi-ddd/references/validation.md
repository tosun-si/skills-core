# Validation with Veto

Read this when a domain object must enforce invariants, or when an input (an
import, a batch of raw rows, a request) must report **all** its errors at once,
not only the first.

Use [Veto](https://github.com/tosun-si/veto) (`fr.groupbees:veto`): immutable,
fluent validators built on plain `Predicate`s, a sealed `Valid` / `Invalid`
result, runtime `ValidationException` only. It has **no dependency** (JPMS
module, Java 17+), so it is the one library allowed in `domain`, next to the
JDK. Don't hand-roll an accumulating validator, and don't use Vavr's
`Validation` (it would bring Vavr into the domain).

```xml
<dependency>
    <groupId>fr.groupbees</groupId>
    <artifactId>veto</artifactId>
    <version>0.1.0</version>
</dependency>
```

## Where each kind of validation goes

| What | Where | With |
|---|---|---|
| Invariant of a value object (`TeamName`, `Goals`) | compact constructor, `domain` | a `Check` and `require(path, value)` |
| Rule between fields of an aggregate | compact constructor or factory, `domain` | `Validator.rule(predicate, message)` + `require` |
| Raw input with every error (row, document, request) | the adapter's mapper (anti-corruption layer) | a `Validator<RawRow>`, `validate` or `require` |
| Batch: keep the good rows, report the bad ones | the adapter, or the use case | `validate` + `switch` on the sealed result |

A validator is immutable: declare it once as a `static final` constant and
reuse it (thread-safe, testable on its own).

## Value object: one invariant, fail fast

```java
import static fr.groupbees.veto.Checks.length;
import static fr.groupbees.veto.Checks.notBlank;

public record TeamName(String value) {

    private static final Check<String> NAME = notBlank().then(length(2, 50));

    public TeamName {
        value = NAME.require("team", value);
    }
}
```

`require` returns the value, with its own type, or throws a
`ValidationException` holding the violation (`team: must not be blank`).
Don't validate `this` in a compact constructor: its fields are not assigned
yet. Validate the parameters, as above.

## Raw input: every error at once, in the anti-corruption mapper

The adapter receives raw data (strings, `"-"`, nulls). Its mapper validates the
raw row with every rule, then builds the typed domain object. The domain never
parses raw formats.

```java
final class PlayerStatsRowMapper {

    static final Validator<RawRow> RAW_ROW = Validator.of(RawRow.class)
            .rule("nationality", RawRow::nationality, notBlank())
            .rule("fifaRanking", RawRow::fifaRanking, notNull().then(min(1)))
            .rule("playerName", RawRow::playerName, notBlank().then(length(1, 100)))
            .rule("goals", RawRow::goals, matches("\\d+").withMessage("must be a number"));

    static PlayerStatsRaw toDomain(RawRow row) {
        var valid = RAW_ROW.require(row);
        return new PlayerStatsRaw(valid.nationality(), valid.fifaRanking(), valid.playerName(),
                Integer.parseInt(valid.goals()));
    }
}
```

All the rules run: an invalid row throws one `ValidationException` with every
violation and its path:

```
[nationality: must not be blank, fifaRanking: must be greater than or equal to 1,
 playerName: must not be blank, goals: must be a number]
```

Your own predicates are first class: `.rule("age", Person::age, age -> age >= 18, "must be an adult")`.
Nested objects and collections: `nested("address", …)`, `each("players", …)`
give paths such as `players[3].name`.

## Batch: keep the good rows, report the bad ones

Validate each row once and switch on the sealed result: the compiler checks that
both cases are handled.

```java
sealed interface RowResult permits Accepted, Rejected {}
record Accepted(PlayerStatsRaw stats) implements RowResult {}
record Rejected(RawRow row, List<Violation> violations) implements RowResult {}

record Parsed(List<PlayerStatsRaw> valid, List<Rejected> rejected) {}

Parsed parse(List<RawRow> rows) {
    var results = rows.stream().map(this::toResult).toList();
    return new Parsed(
            results.stream().filter(Accepted.class::isInstance).map(Accepted.class::cast).map(Accepted::stats).toList(),
            results.stream().filter(Rejected.class::isInstance).map(Rejected.class::cast).toList());
}

private RowResult toResult(RawRow row) {
    return switch (RAW_ROW.validate(row)) {
        case Valid<RawRow>(var valid) -> new Accepted(PlayerStatsRowMapper.toDomain(valid));
        case Invalid<RawRow>(var violations) -> new Rejected(row, violations);
    };
}
```

All or nothing instead (one bad row rejects the batch, with every violation):
`Validation.sequence(rows.stream().map(RAW_ROW::validate).toList())`.

## Building from independent validations

`Validation.combine` builds the value only when every part is valid, and
accumulates the violations otherwise:

```java
Validation<Address> address = Validation.combine(
        STREET.validate(street),
        ZIP_CODE.validate(zipCode),
        Address::new);
```

## HTTP: violations as a ProblemDetail

`ValidationException` is a `RuntimeException`: let it reach the web adapter's
advice and map it once.

```java
@ExceptionHandler(ValidationException.class)
ProblemDetail onInvalidInput(ValidationException e) {
    var problem = ProblemDetail.forStatusAndDetail(HttpStatus.BAD_REQUEST, "Invalid input");
    problem.setProperty("violations", e.violations().stream().map(this::toError).toList());
    return problem;
}

private Map<String, String> toError(Violation violation) {
    return Map.of("path", violation.path(), "message", violation.message());
}
```

`Violation.rejectedValue()` is kept out of `toString()`, so sensitive values
don't end up in the logs: don't put it back in the response either.

## Tests

Test a validator on its own, no Spring:

```java
@Test
void givenBlankNationalityAndZeroRanking_whenValidate_thenBothViolationsAreReported() {
    // Given.
    var row = new RawRow(" ", 0, "Mbappe", "8");

    // When.
    var violations = PlayerStatsRowMapper.RAW_ROW.validate(row).violations();

    // Then.
    assertThat(violations).extracting(Violation::path).containsExactly("nationality", "fifaRanking");
}
```
