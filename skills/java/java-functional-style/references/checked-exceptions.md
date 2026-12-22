# Checked exceptions in functional Java

Read this when a lambda calls a JDK or library method that throws a checked
exception (`IOException`, `InterruptedException`, `ExecutionException`,
`URISyntaxException`, …) and the extracted-method rule of the skill is not
enough.

## Why the JDK has no answer

`java.util.function` interfaces declare no `throws`, so a lambda cannot throw a
checked exception. No `Try`, `Either` or `Result` type exists in the JDK (as of
Java 25). The options are: translate in a method, a small helper in your own
code, or Vavr.

## Option A — a small `Unchecked` helper (no dependency)

When the same wrap appears in many places, one 30-line helper in a shared
`infrastructure` (or `support`) package beats repeating try/catch:

```java
@FunctionalInterface
public interface ThrowingFunction<T, R> {
    R apply(T value) throws Exception;
}

@FunctionalInterface
public interface ThrowingSupplier<T> {
    T get() throws Exception;
}

public final class Unchecked {

    private Unchecked() {}

    public static <T, R> Function<T, R> function(ThrowingFunction<T, R> function) {
        return value -> {
            try {
                return function.apply(value);
            } catch (Exception e) {
                throw unchecked(e);
            }
        };
    }

    public static <T> Supplier<T> supplier(ThrowingSupplier<T> supplier) {
        return () -> {
            try {
                return supplier.get();
            } catch (Exception e) {
                throw unchecked(e);
            }
        };
    }

    private static RuntimeException unchecked(Exception e) {
        return switch (e) {
            case RuntimeException runtime -> runtime;
            case IOException io -> new UncheckedIOException(io);
            case InterruptedException interrupted -> {
                Thread.currentThread().interrupt();
                yield new IllegalStateException("interrupted", interrupted);
            }
            default -> new IllegalStateException(e);
        };
    }
}

// usage
List<String> contents = paths.stream()
        .map(Unchecked.function(Files::readString))
        .toList();
```

- Always restore the interrupt flag on `InterruptedException`.
- Keep the helper in infrastructure code: the domain never needs it.
- The helper is the one place allowed a block lambda: it *is* the named method.

## Option B — Vavr `Try` (failure as a value)

Use it when the code does something with the failure: fall back, retry,
collect, compose several fallible calls. Dependency: `io.vavr:vavr` (take the
latest version from Maven Central). Keep it in adapters.

```java
// fall back to a default
Duration timeout = Try.of(() -> Duration.parse(raw))
        .getOrElse(Duration.ofSeconds(30));

// translate to a domain-specific runtime exception, keeping the cause
QuerySnapshot snapshot = Try.of(query::get)
        .getOrElseThrow(cause -> new StatsReadException("Firestore query failed", cause));

// compose fallible steps; the first failure short-circuits
Try<Report> report = Try.of(() -> Files.readString(path))
        .map(Report::parse)
        .flatMap(this::enrich)            // enrich returns Try<Report>
        .onFailure(e -> log.warn("report {} skipped", path, e));

// collect successes and failures of a batch
var results = paths.stream().map(p -> Try.of(() -> load(p))).toList();
var loaded = results.stream().filter(Try::isSuccess).map(Try::get).toList();
var failed = results.stream().filter(Try::isFailure).map(Try::getCause).toList();
```

- End a `Try` chain by unwrapping it at the adapter boundary
  (`getOrElseThrow`, `getOrElse`, `fold`): ports return plain values or
  `Optional`, never `Try`, so the application layer does not depend on Vavr.
- Do not use Vavr collections (`io.vavr.collection.List`) next to JDK ones: two
  `List` types in one codebase is worse than either.
- Prefer a record to `Tuple2`: `record TopScorers(int goals, List<Player> players)`
  names what `_1` and `_2` mean.

## Option C — Spring's `ThrowingFunction`

In a Spring project, spring-core already ships the wrapper:

```java
import org.springframework.util.function.ThrowingFunction;

paths.stream()
        .map(ThrowingFunction.of(Files::readString, UncheckedIOException::new))
        .toList();
```

The exception factory receives `(message, cause)`. Fine in adapters; keep
Spring types out of the domain and application layers.

## `CompletableFuture` and `Future.get`

`future.join()` throws the unchecked `CompletionException` instead of
`ExecutionException`: use it in streams over futures. A Google `ApiFuture` only
has `get()`: unwrap it in the adapter with `Try.of(future::get)` or
`Unchecked.supplier(future::get)`.
