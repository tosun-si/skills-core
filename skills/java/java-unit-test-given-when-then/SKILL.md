---
name: java-unit-test-given-when-then
description: Writes Java unit tests in the Given-When-Then convention with JUnit Jupiter (JUnit 5 API, same in JUnit 6) and AssertJ — givenX_whenY_thenZ method names, // Given. // When. // Then. blocks, one behavior per test, fluent AssertJ assertions (isEqualTo on records, extracting, containsExactly, assertThatThrownBy, soft assertions), @ParameterizedTest with @MethodSource or @CsvSource, in-memory fakes of ports rather than mocks, JSON fixtures for use-case scenarios, and no Spring context for unit tests. Trigger when writing, generating or reviewing Java unit tests, adding tests for a domain model, use case or service, converting JUnit 4 or assertEquals tests, or setting up JUnit and AssertJ in a Maven project.
---

# Java unit tests — Given / When / Then

## Stack

- **JUnit Jupiter** (`org.junit.jupiter`): the JUnit 5 programming model, unchanged
  in JUnit 6. Import the version through the `junit-bom`; with Spring Boot,
  `spring-boot-starter-test` already brings JUnit, AssertJ and Mockito.
- **AssertJ** (`assertj-core`) for every assertion. No `assertEquals`,
  `assertTrue`, Hamcrest.
- **No Spring context** in unit tests: build the class under test with `new`.
  `@SpringBootTest` is for a handful of integration tests.

```xml
<dependencyManagement>
  <dependencies>
    <dependency>
      <groupId>org.junit</groupId>
      <artifactId>junit-bom</artifactId>
      <version>${junit.version}</version>
      <type>pom</type>
      <scope>import</scope>
    </dependency>
  </dependencies>
</dependencyManagement>
<dependencies>
  <dependency>
    <groupId>org.junit.jupiter</groupId>
    <artifactId>junit-jupiter</artifactId>
    <scope>test</scope>
  </dependency>
  <dependency>
    <groupId>org.assertj</groupId>
    <artifactId>assertj-core</artifactId>
    <version>${assertj.version}</version>
    <scope>test</scope>
  </dependency>
</dependencies>
```

## Naming

- Class: `<ClassUnderTest>Test`, same package as the class, package-private.
- Method: `given<Precondition>_when<Action>_then<ExpectedResult>`, camelCase
  inside each part, package-private, `void`.

| Method | Reads as |
|---|---|
| `givenPaidOrder_whenInvoice_thenSendsInvoiceWithOrderTotal` | happy path |
| `givenUnknownOrderId_whenInvoice_thenThrowsOrderNotFound` | error path |
| `givenNoGoalkeeper_whenCreateTeamStats_thenThrowsDomainException` | invariant |
| `givenEmptyRepository_whenExecute_thenReturnsEmptyList` | edge case |

The name states the behavior, not the method: `whenInvoice`, not
`testInvoiceMethod`. No `@DisplayName` needed — the name already reads.

## Structure

Three blocks, marked with `// Given.`, `// When.`, `// Then.`; one action in
*When*; assertions only in *Then*. When nothing needs arranging, keep the
`// Given.` block with the inputs anyway.

```java
class InvoiceServiceTest {

    private static final Clock FIXED_CLOCK = Clock.fixed(Instant.parse("2026-03-01T10:00:00Z"), ZoneOffset.UTC);

    private final InMemoryOrderRepository orders = new InMemoryOrderRepository();
    private final InMemoryInvoiceSender sender = new InMemoryInvoiceSender();
    private final InvoiceService service = new InvoiceService(orders, sender, FIXED_CLOCK);

    @Test
    void givenPaidOrder_whenInvoice_thenSendsInvoiceWithOrderTotal() {
        // Given.
        var order = OrderFixtures.paidOrder("o-1", Money.eur("120.00"));
        orders.save(order);

        // When.
        var invoice = service.invoice(order.id());

        // Then.
        assertThat(invoice.total()).isEqualTo(Money.eur("120.00"));
        assertThat(invoice.issuedOn()).isEqualTo(LocalDate.of(2026, 3, 1));
        assertThat(sender.sent()).containsExactly(invoice);
    }

    @Test
    void givenUnknownOrderId_whenInvoice_thenThrowsOrderNotFound() {
        // Given.
        var unknown = new OrderId("missing");

        // When.
        var thrown = catchThrowable(() -> service.invoice(unknown));

        // Then.
        assertThat(thrown)
                .isInstanceOf(OrderNotFoundException.class)
                .hasMessageContaining("missing");
        assertThat(sender.sent()).isEmpty();
    }
}
```

- Fresh fixture per test: JUnit creates one instance per test method, so plain
  field initializers replace most `@BeforeEach`.
- Inject a fixed `Clock`; never assert against `Instant.now()`.
- `catchThrowable` keeps When and Then apart; `assertThatThrownBy(...)` is fine
  for one-liners.

## AssertJ cheatsheet

| Need | Use |
|---|---|
| Whole value (records have `equals`) | `assertThat(actual).isEqualTo(expected)` |
| Ignore generated fields | `usingRecursiveComparison().ignoringFields("id", "createdAt")` |
| One field of each element | `extracting(Order::id).containsExactly(id1, id2)` |
| Several fields | `extracting(Order::id, Order::status).containsExactly(tuple(id1, PAID), …)` |
| Order does not matter | `containsExactlyInAnyOrder(...)` |
| Size / emptiness | `hasSize(3)`, `isEmpty()`, `singleElement()` |
| Optional | `assertThat(opt).hasValue(x)`, `isEmpty()`, `get().extracting(...)` |
| Exceptions | `catchThrowable` + `isInstanceOf` / `hasMessageContaining` / `hasCauseInstanceOf` |
| Many checks, all reported | `assertSoftly(softly -> softly.assertThat(...)…)` |
| Decimals | `isEqualByComparingTo(new BigDecimal("1.50"))`, `isCloseTo(x, within(0.01))` |
| JSON | `json-unit-assertj`: `assertThatJson(actual).isEqualTo(expectedJson)` |

Prefer one `isEqualTo` on an expected record over ten field assertions: the
failure diff shows every difference at once.

## Parameterized tests

```java
@ParameterizedTest(name = "{0} → {1}")
@MethodSource("stylesByScores")
void givenScores_whenClassifyStyle_thenReturnsStyle(Scores scores, TeamStyle expected) {
    // When.
    var style = TeamStyle.of(scores.offensive(), scores.defensive());

    // Then.
    assertThat(style).isEqualTo(expected);
}

static Stream<Arguments> stylesByScores() {
    return Stream.of(
            arguments(new Scores(30, 10), TeamStyle.OFFENSIVE),
            arguments(new Scores(10, 30), TeamStyle.DEFENSIVE),
            arguments(new Scores(12, 10), TeamStyle.BALANCED));
}
```

- `@CsvSource` for scalar tables, `@EnumSource` to cover every constant,
  `@NullAndEmptySource` + `@ValueSource` for blank-string validation.
- A parameter that is a record of the inputs beats six positional arguments.
- Name the cases (`name = …`) so the report says which one failed.

## Test doubles

1. **Real objects** for the domain: records and domain services are cheap.
2. **In-memory fakes** for ports, in `src/test/java/.../fake/`, reused
   everywhere:

   ```java
   public final class InMemoryOrderRepository implements OrderRepository {
       private final Map<OrderId, Order> orders = new LinkedHashMap<>();

       public void save(Order order) { orders.put(order.id(), order); }

       @Override
       public Optional<Order> findById(OrderId id) { return Optional.ofNullable(orders.get(id)); }

       @Override
       public List<Order> findPaidSince(LocalDate date) {
           return orders.values().stream().filter(order -> order.isPaidSince(date)).toList();
       }
   }
   ```

3. **Mockito** only for an interaction a fake cannot express cheaply (a call
   that must *not* happen with a costly external system), with
   `@ExtendWith(MockitoExtension.class)`, strict stubs, `verifyNoMoreInteractions`
   sparingly.

## Scenario data

Use-case scenarios with large inputs live as JSON files next to the test:
`src/test/resources/usecases/<use-case>/<scenario>_input.json` and
`<scenario>_expected.json`, loaded by one `JsonTestDataLoader` (Jackson, records
supported) and compared with `isEqualTo` or `assertThatJson`. Small inputs stay
in code through fixture factories (`OrderFixtures.paidOrder(...)`) — read
[references/fixtures-and-loader.md](references/fixtures-and-loader.md) for both.

## Don't

- `public` test classes or methods, JUnit 4 (`org.junit.Test`), `assertEquals`.
- Several *When* steps in one test: split it.
- Logic (`if`, loops) in a test; computing the expected value with the code under test.
- `Thread.sleep`, real clocks, real network in unit tests.
- `@SpringBootTest` to test a domain object or a use case.
- Asserting on `toString()` or log output instead of returned values.
