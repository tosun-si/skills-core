# Fixtures and the JSON test-data loader

Read this when a test needs non-trivial input data: a fixture factory for
small objects built in code, a JSON loader for scenario files.

## Fixture factories (small data, in code)

One `final` class per aggregate in `src/test/java/.../fixtures/`, static
methods named after the state they build, defaults for everything the test
does not care about:

```java
public final class OrderFixtures {

    private static final CustomerId CUSTOMER = new CustomerId("c-1");

    private OrderFixtures() {}

    public static Order paidOrder(String id, Money total) {
        return new Order(new OrderId(id), CUSTOMER, List.of(line(total)), OrderStatus.PAID);
    }

    public static Order placedOrder(String id) {
        return Order.placed(new OrderId(id), CUSTOMER, List.of(line(Money.eur("10.00"))));
    }

    private static OrderLine line(Money amount) {
        return new OrderLine(new Sku("SKU-1"), 1, amount);
    }
}
```

Need a variation? Derive it from a fixture with the record's `withX` method
(`paidOrder("o-1", total).withStatus(CANCELLED)`) rather than adding a
parameter to every factory.

## JSON scenario files (large data)

Layout:

```
src/test/resources/usecases/team-stats/
├── france_team_input.json
├── france_team_expected.json
├── edge_no_goals_input.json
└── edge_no_goals_expected.json
```

Loader (Jackson handles records natively since 2.12):

```java
public final class JsonTestDataLoader {

    private static final ObjectMapper MAPPER = JsonMapper.builder()
            .addModule(new JavaTimeModule())
            .disable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
            .build();

    private JsonTestDataLoader() {}

    public static <T> List<T> loadList(String resource, Class<T> type) {
        var listType = MAPPER.getTypeFactory().constructCollectionType(List.class, type);
        return read(resource, listType);
    }

    public static <T> T load(String resource, Class<T> type) {
        return read(resource, MAPPER.constructType(type));
    }

    private static <T> T read(String resource, JavaType type) {
        try (var stream = JsonTestDataLoader.class.getResourceAsStream(resource)) {
            if (stream == null) throw new IllegalArgumentException("test resource not found: " + resource);
            return MAPPER.readValue(stream, type);
        } catch (IOException e) {
            throw new UncheckedIOException("cannot read test resource " + resource, e);
        }
    }
}
```

A parameterized test over every scenario of a use case:

```java
@ParameterizedTest(name = "{0}")
@ValueSource(strings = {"france_team", "argentina_team", "edge_no_goals", "edge_tied_scorers"})
void givenScenarioInput_whenExecute_thenReturnsExpectedStats(String scenario) {
    // Given.
    rawRepository.saveAll(loadList(BASE + scenario + "_input.json", PlayerStatsRaw.class));
    var expected = loadList(BASE + scenario + "_expected.json", TeamStats.class);

    // When.
    var result = useCase.execute();

    // Then.
    assertThat(result).containsExactlyInAnyOrderElementsOf(expected);
}
```

- One input/expected pair per scenario; the scenario name is the test-case name.
- Keep expected files small enough to review in a PR; trim fields the test does
  not check and compare with `usingRecursiveComparison().ignoringFields(...)`.
- Do not regenerate expected files from the code under test without reviewing
  the diff: that turns the test into a snapshot of the bugs.
