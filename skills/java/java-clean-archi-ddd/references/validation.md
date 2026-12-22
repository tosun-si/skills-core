# Accumulating validation, immutable

Read this when a domain object must report **all** its validation errors at
once (an import, a batch of raw rows, a form), not only the first. For a single
invariant, a plain `if … throw` in the compact constructor is enough.

## The validator

A small, immutable, fluent validator in the domain (JDK only). Each `check`
returns a new instance; nothing is shared or mutated.

```java
public record Validation<T>(T value, List<String> errors) {

    public Validation {
        errors = List.copyOf(errors);
    }

    public static <T> Validation<T> of(T value) {
        return new Validation<>(value, List.of());
    }

    public <F> Validation<T> check(Function<T, F> field, Predicate<F> rule, String message) {
        return rule.test(field.apply(value))
                ? this
                : new Validation<>(value, Stream.concat(errors.stream(), Stream.of(message)).toList());
    }

    public T orElseThrow() {
        if (errors.isEmpty()) return value;
        throw new DomainValidationException(errors);
    }
}

public final class DomainValidationException extends RuntimeException {
    private final List<String> errors;

    public DomainValidationException(List<String> errors) {
        super(String.join("; ", errors));
        this.errors = List.copyOf(errors);
    }

    public List<String> errors() { return errors; }
}
```

## Using it in a compact constructor

Validate the **parameters** through a small record of them, not `this` (its
fields are not assigned yet inside a compact constructor):

```java
public record PlayerStatsRaw(String nationality, int fifaRanking, String playerName /* … */) {

    public PlayerStatsRaw {
        Validation.of(new Fields(nationality, fifaRanking, playerName))
                .check(Fields::nationality, PlayerStatsRaw::isPresent, "nationality must not be blank")
                .check(Fields::fifaRanking, ranking -> ranking > 0, "fifaRanking must be positive")
                .check(Fields::playerName, PlayerStatsRaw::isPresent, "playerName must not be blank")
                .orElseThrow();
    }

    private record Fields(String nationality, int fifaRanking, String playerName) {}

    private static boolean isPresent(String value) {
        return value != null && !value.isBlank();
    }
}
```

Or validate **before** construction, in a static factory, when the raw input
is a different type (a row, a document):

```java
public static PlayerStatsRaw from(RawRow row) {
    var valid = Validation.of(row)
            .check(RawRow::nationality, PlayerStatsRaw::isPresent, "nationality must not be blank")
            .check(RawRow::fifaRanking, ranking -> ranking > 0, "fifaRanking must be positive")
            .orElseThrow();
    return new PlayerStatsRaw(valid.nationality(), valid.fifaRanking(), valid.playerName());
}
```

## Batch: keep the good rows, report the bad ones

```java
sealed interface RowResult permits Accepted, Rejected {}
record Accepted(PlayerStatsRaw stats) implements RowResult {}
record Rejected(RawRow row, List<String> errors) implements RowResult {}

record Parsed(List<PlayerStatsRaw> valid, List<Rejected> rejected) {}

Parsed parse(List<RawRow> rows) {
    var results = rows.stream().map(this::tryParse).toList();
    return new Parsed(
            results.stream().filter(Accepted.class::isInstance).map(Accepted.class::cast).map(Accepted::stats).toList(),
            results.stream().filter(Rejected.class::isInstance).map(Rejected.class::cast).toList());
}

private RowResult tryParse(RawRow row) {
    try {
        return new Accepted(PlayerStatsRaw.from(row));
    } catch (DomainValidationException e) {
        return new Rejected(row, e.errors());
    }
}
```

Vavr's `Validation` (applicative, `combine`) does the same with more type
machinery; it would bring Vavr into the domain, which we avoid.
