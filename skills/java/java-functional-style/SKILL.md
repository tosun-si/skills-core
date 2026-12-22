---
name: java-functional-style
description: Functional, immutable and fluent style for modern Java (21+, 25 LTS by default) — records for data, immutable collections, expression lambdas and method references (a multi-line lambda becomes a named private method), Stream API pipelines, Optional as a return type only, switch expressions with sealed interfaces and record patterns instead of nested ifs, runtime exceptions only, checked exceptions of JDK calls handled at the edge (extracted method, Vavr Try or a small Unchecked helper), constructor injection, and pure logic separated from I/O. Trigger when writing, refactoring or reviewing Java business logic, data transformations, models or services, when code mutates shared state, nests ifs, uses block lambdas, Lombok or checked exceptions in lambdas, or when asked for FP-style, cleaner or more expressive Java. For the project layout see java-hexagonal or java-clean-archi-ddd.
---

# Java functional style

## Context

We write Java in a **functional, immutable, fluent** style: concise, expressive
code that reads as a pipeline of named steps. Java is not Haskell: the goal is
code that is easy to reason about and to test, not monads everywhere. Modern
Java gives most of the toolbox natively — records, sealed types, pattern
matching, switch expressions, streams, `Optional`.

Baseline: **Java 25 (LTS)**; everything below also compiles on 21 unless noted.
No Lombok in new code: records replace `@Value` / `@Data`, constructors replace
`@RequiredArgsConstructor`.

Project layout (where pure code and adapters live) is owned by the
`java-hexagonal` and `java-clean-archi-ddd` skills; tests by
`java-unit-test-given-when-then`.

## Rules

1. **Data is a record.** Value objects, DTOs, commands, results, events: `record`.
   Validate and copy defensively in the compact constructor.
2. **Nothing mutates after construction.** `private final` fields, unmodifiable
   collections (`List.of`, `List.copyOf`, `Stream.toList()`), "modification" =
   a new instance (`withStatus(...)`).
3. **Expression lambdas only.** A lambda is one expression. As soon as it needs
   braces, extract a **private method named after the intent** and pass it as a
   method reference.
4. **Method reference whenever one exists** (`Order::total`, `this::toLine`,
   `Objects::nonNull`, `String::isBlank`).
5. **Stream API for transformations**, never for side effects (no `forEach`
   that fills an outer list, no logic in `peek`).
6. **`Optional` is a return type.** Never a field, a parameter or a collection
   element. No `get()`, no `isPresent()` + `get()`.
7. **Switch expressions over `if`/`else if` chains**, exhaustive over sealed
   types and enums (no `default` so the compiler catches a new case).
8. **Runtime exceptions only.** Checked exceptions from the JDK or a library are
   converted at the edge, in the adapter that calls them.
9. **Constructor injection only**: one constructor, `private final` fields, no
   field or setter injection, no `@Autowired` (implicit on a single constructor).
10. **Pure core, effects at the edges**: business rules take values and return
    values; I/O, clock, randomness and logging stay in adapters and are injected.

## Records and immutability

```java
public record Order(OrderId id, CustomerId customer, List<OrderLine> lines, OrderStatus status) {

    public Order {
        requireNonNull(id, "id");
        requireNonNull(customer, "customer");
        requireNonNull(status, "status");
        lines = List.copyOf(lines);                       // defensive + unmodifiable
        if (lines.isEmpty()) throw new InvalidOrderException(id, "an order needs at least one line");
    }

    public static Order placed(OrderId id, CustomerId customer, List<OrderLine> lines) {
        return new Order(id, customer, lines, OrderStatus.PLACED);
    }

    public Money total() {
        return lines.stream()
                .map(OrderLine::amount)
                .reduce(Money.ZERO, Money::plus);
    }

    public Order withStatus(OrderStatus newStatus) {
        return new Order(id, customer, lines, newStatus);
    }
}

public record OrderId(String value) {
    public OrderId {
        requireNonNull(value, "value");
        if (value.isBlank()) throw new IllegalArgumentException("OrderId must not be blank");
    }
}
```

- **Wrap primitives with meaning** in single-field records (`OrderId`, `Money`,
  `Email`): the compiler then refuses `findOrder(customerId)`.
- A record is **shallowly** immutable: `List.copyOf` in the compact constructor
  is what makes it deep. Never expose a mutable array or `Date`.
- Compact constructors validate **parameters**, never `this` (it is not
  assigned yet).
- Many fields or several optional ones → a static factory per use
  (`Order.placed(...)`), or a small fluent builder that ends with the record
  constructor. Never a setter.
- Use `var` for locals when the right-hand side shows the type.

## Lambdas: one expression, or a named method

```java
// ❌ block lambda: logic hidden in an anonymous blob, nothing to name or test
var lines = orders.stream()
        .map(o -> {
            var total = o.total();
            var label = o.customer().value() + " " + total.format();
            return new InvoiceLine(o.id(), label, total);
        })
        .toList();

// ✅ the step has a name, the pipeline reads as a sentence
var lines = orders.stream()
        .map(this::toInvoiceLine)
        .toList();

private InvoiceLine toInvoiceLine(Order order) {
    var total = order.total();
    return new InvoiceLine(order.id(), order.customer().value() + " " + total.format(), total);
}
```

Short expression lambdas that capture a local are fine:
`filter(order -> order.total().isGreaterThan(threshold))`. When the same
predicate appears twice, or reads badly inline, give it a name (a method or a
`static Predicate<Order> above(Money threshold)` factory).

Why: the method name documents the step, it is unit-testable, stack traces show
`toInvoiceLine` instead of `lambda$main$0`, and the pipeline stays one call per
line.

## Fluent pipelines

One operation per line, static imports for the vocabulary
(`Collectors.groupingBy`, `Comparator.comparing`), the terminal step last:

```java
Map<CustomerId, Money> revenueByCustomer(List<Order> orders) {
    return orders.stream()
            .filter(Order::isPaid)
            .collect(groupingBy(Order::customer, reducing(Money.ZERO, Order::total, Money::plus)));
}

List<Order> topOrders(List<Order> orders, int limit) {
    return orders.stream()
            .sorted(comparing(Order::total).reversed())
            .limit(limit)
            .toList();
}
```

Toolbox: `toList()` (unmodifiable), `toUnmodifiableMap`, `groupingBy`,
`partitioningBy`, `teeing` (two aggregates in one pass), `mapMulti`,
`takeWhile` / `dropWhile`, `Stream.iterate(seed, hasNext, next)`, and on 24+
`Stream.gather(Gatherers.windowFixed(n))` for windows and scans. A plain `for`
loop is acceptable when a stream would need mutable state to work; extract it
in a method that returns a value.

## Optional

```java
Optional<Customer> findById(CustomerId id);          // port: absence is normal

String displayName(CustomerId id) {
    return customers.findById(id)
            .map(Customer::displayName)
            .orElse("unknown");
}

Customer existing(CustomerId id) {
    return customers.findById(id)
            .orElseThrow(() -> new CustomerNotFoundException(id));
}
```

Convert nullable values from a library **once**, at the boundary
(`Optional.ofNullable(doc.getString("email"))`). Inside the core nothing is
`null`: missing values are `Optional` results or an explicit variant of a sealed
type.

## Switch expressions, sealed types, pattern matching

```java
public sealed interface PaymentResult permits Paid, Declined, Pending {}
public record Paid(PaymentId id, Money amount) implements PaymentResult {}
public record Declined(String reason) implements PaymentResult {}
public record Pending(Instant retryAt) implements PaymentResult {}

OrderStatus nextStatus(PaymentResult result) {
    return switch (result) {
        case Paid _ -> OrderStatus.PAID;
        case Declined(var reason) when reason.startsWith("fraud") -> OrderStatus.BLOCKED;
        case Declined _ -> OrderStatus.PAYMENT_FAILED;
        case Pending _ -> OrderStatus.AWAITING_PAYMENT;
    };   // no default: a new variant breaks the build here, not in production
}
```

- Prefer a sealed interface of records to a class hierarchy or a status enum with
  nullable fields: each variant carries exactly its data.
- Unnamed `_` patterns are final since Java 22; on 21 name the variable.
- Two-way choices stay a ternary or a guard clause; three or more branches → a
  switch. Nested `if`s inside loops → a stream with named predicates.

## Exceptions

- **Runtime exceptions only** in our code. One base per bounded context
  (`OrderException extends RuntimeException`), specific subclasses carrying the
  data (`OrderNotFoundException(OrderId id)`). Map them to HTTP / exit codes in
  one place at the edge.
- **Never swallow**: no `catch (Exception e) { log.error(...); }` that carries on.
  Catch only to translate (with the cause) or to recover with a real fallback.
- No `@SneakyThrows`, no "sneaky throw" tricks: they hide a checked exception
  from the compiler and from callers.

### Checked exceptions inside lambdas

The JDK has **no native `Try`**. Pick, in this order:

| Situation | Use |
|---|---|
| The failure just has to propagate | **Extract a method** that catches and rethrows as a runtime exception (`UncheckedIOException` for `IOException`), then use it as a method reference. Zero dependency, same rule as for block lambdas. |
| The failure is a value: recover, fall back, collect failures, compose several calls | **Vavr `Try`** (`io.vavr:vavr`), in adapters only. |
| Spring project, inline wrap | `org.springframework.util.function.ThrowingFunction` (spring-core 6+). |

```java
// 1. extracted method
List<Config> configs = paths.stream().map(this::readConfig).toList();

private Config readConfig(Path path) {
    try {
        return Config.parse(Files.readString(path));
    } catch (IOException e) {
        throw new UncheckedIOException("cannot read config " + path, e);
    }
}

// 2. Vavr Try when the failure is handled as a value
QuerySnapshot snapshot = Try.of(query::get)
        .getOrElseThrow(cause -> new StatsReadException("Firestore query failed", cause));
```

Keep Vavr out of the domain: the domain does no I/O, so it never meets a checked
exception, and its types stay JDK-only (a record instead of `Tuple2`). The
`Unchecked` helper alternative and more `Try` patterns are in
[references/checked-exceptions.md](references/checked-exceptions.md).

## Dependency injection and separation of concerns

```java
public final class InvoiceService {

    private final OrderRepository orders;
    private final InvoiceSender sender;
    private final Clock clock;

    public InvoiceService(OrderRepository orders, InvoiceSender sender, Clock clock) {
        this.orders = orders;
        this.sender = sender;
        this.clock = clock;
    }

    public Invoice invoice(OrderId id) {
        var order = orders.findById(id).orElseThrow(() -> new OrderNotFoundException(id));
        var invoice = Invoices.from(order, LocalDate.now(clock));   // pure
        sender.send(invoice);                                       // effect, through a port
        return invoice;
    }
}
```

- Dependencies are **interfaces** (ports) passed to the constructor; the class
  never builds its clients (`BigQueryOptions.getDefaultInstance()` belongs in the
  wiring, not in a method).
- Inject a `Clock` instead of calling `Instant.now()` in logic.
- Pure functions (`Invoices.from`) need no injection: static methods on a
  `final` utility class, or methods on the record they compute from.
- Split a class when its methods serve two reasons to change (business rule vs
  storage format), not by reflex: one small service with three pure helpers is
  fine.

## Don't

- `null` returns, nullable parameters, `Optional` fields.
- Getters/setters on data classes, Lombok, mutable DTOs.
- Block lambdas, `forEach` filling an outer collection, `peek` with logic.
- `if`/`else if` ladders over a type or status: use a sealed type + switch.
- Checked exceptions in signatures of domain or application code.
- Field injection, `@Autowired`, `new` of an infrastructure client inside a service.
