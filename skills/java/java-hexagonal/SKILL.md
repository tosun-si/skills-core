---
name: java-hexagonal
description: Plain hexagonal architecture (ports and adapters) for Java services, jobs and CLIs, without DDD tactical patterns or clean-architecture layers — one module with core (records and pure rules, JDK only), port (driven interfaces), service (one class per capability, ports injected by constructor), adapter/in and adapter/out, and a single wiring point (Spring @Configuration or a plain main), in-memory fakes in tests and an ArchUnit test that enforces the dependency rule. Trigger when starting a Java service or batch job that needs swappable infrastructure and testable logic but no aggregates or use-case classes, when adding a port, adapter or entrypoint to such a project, or when choosing between this layout and java-clean-archi-ddd. For coding style see java-functional-style.
---

# Java hexagonal (ports and adapters, no DDD)

Keep what hexagonal brings — business logic independent of frameworks and
infrastructure, adapters you can swap, tests without the cloud — and drop the
ceremony: no aggregates or domain events, no use-case class per operation, no
three-layer package tree.

## Pick the right skill

| The project is… | Use |
|---|---|
| A service, batch job or CLI with a few operations, logic worth testing alone, one or more infrastructures (BigQuery, Firestore, HTTP API, GCS) | **this skill** |
| A rich business domain (invariants across entities, aggregates, ubiquitous language), several teams or a long life, many use cases | `java-clean-archi-ddd` |
| A script or a thin CRUD over one table | neither: one package, records and a repository |

Moving from this layout to the layered one later is mechanical (`core` →
`domain`, `service` → `application/usecase`, `adapter` → `infrastructure`),
so start here when in doubt.

## Layout

One Maven module, one root package:

```
src/main/java/com/acme/billing/
├── core/                     # records, sealed types, pure rules, exceptions — JDK only
│   ├── Invoice.java
│   ├── InvoiceLine.java
│   ├── Invoices.java         # pure functions: Invoices.from(order, date)
│   └── BillingException.java
├── port/                     # driven ports: what the core needs from the outside
│   ├── OrderRepository.java
│   └── InvoiceSender.java
├── service/                  # the operations, entrypoints call these
│   └── InvoiceService.java
├── adapter/
│   ├── in/                   # driving adapters: web, CLI, Pub/Sub listener
│   │   └── web/InvoiceController.java
│   └── out/                  # driven adapters: one package per technology
│       ├── bigquery/BigQueryOrderRepository.java
│       └── email/SendGridInvoiceSender.java
└── config/                   # the ONLY place that knows every implementation
    ├── BillingApplication.java
    └── BillingWiring.java
src/test/java/com/acme/billing/
├── core/InvoicesTest.java
├── service/InvoiceServiceTest.java
├── fake/InMemoryOrderRepository.java
└── ArchitectureTest.java
```

## Dependency rule

```
adapter/in ──► service ──► core
                  │
                  ▼
                port ◄── adapter/out
config ──► everything (wiring only)
```

- `core` imports only the JDK (and itself). No Spring, Jackson, Vavr, Google SDK.
- `port` and `service` import `core` and `port`; no framework annotations.
- `adapter` packages never import each other.
- `config` is the only package that names an adapter class.

## Ports

Driven ports only, expressed in core types, named after the need, not the tech:

```java
public interface OrderRepository {
    Optional<Order> findById(OrderId id);
    List<Order> findPaidSince(LocalDate date);
}

public interface InvoiceSender {
    void send(Invoice invoice);
}
```

- **No driving-port interface**: `InvoiceService` *is* the entry. An interface
  with a single implementation and no second caller adds nothing.
- Ports return records, `List` or `Optional`, never an SDK type
  (`QuerySnapshot`, `TableResult`) and never a Vavr `Try`.
- Ports throw runtime exceptions only.

## Service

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
        var invoice = Invoices.from(order, LocalDate.now(clock));
        sender.send(invoice);
        return invoice;
    }

    public List<Invoice> invoicePaidSince(LocalDate date) {
        var today = LocalDate.now(clock);
        return orders.findPaidSince(date).stream()
                .map(order -> Invoices.from(order, today))
                .toList();
    }
}
```

One service per capability (`InvoiceService`, `ReminderService`), several
public methods each. The service orchestrates: read through ports, call pure
core functions, write through ports. A rule with an `if` belongs in `core`.

## Adapters

```java
public final class BigQueryOrderRepository implements OrderRepository {

    private static final String PAID_SINCE_SQL =
            "SELECT * FROM `%s` WHERE status = 'PAID' AND paid_on >= @since";

    private final BigQuery bigQuery;           // client injected, built once in config
    private final String ordersTable;          // project.dataset.table

    public BigQueryOrderRepository(BigQuery bigQuery, String ordersTable) {
        this.bigQuery = bigQuery;
        this.ordersTable = ordersTable;
    }

    @Override
    public List<Order> findPaidSince(LocalDate date) {
        var query = QueryJobConfiguration.newBuilder(PAID_SINCE_SQL.formatted(ordersTable))
                .addNamedParameter("since", QueryParameterValue.date(date.toString()))
                .build();
        return StreamSupport.stream(runQuery(query).iterateAll().spliterator(), false)
                .map(OrderRowMapper::toOrder)
                .toList();
    }

    private TableResult runQuery(QueryJobConfiguration query) {
        try {
            return bigQuery.query(query);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new OrderStoreException("BigQuery query interrupted", e);
        }
    }
    // findById …
}
```

- An adapter **translates**: SDK rows → core records (a `*Mapper` with static
  methods), SDK exceptions → runtime exceptions with the cause. Parsing and
  cleaning raw values ("-", empty strings, `"12%"`) happens here, so the core
  only sees typed data.
- Clients (`BigQuery`, `Firestore`, `HttpClient`) are built once in `config` and
  injected — never `getDefaultInstance()` inside a method.
- Driving adapters (`adapter/in`) map their wire format to a service call and
  back: request/response records for the web, exceptions mapped to status codes
  in one exception handler.

## Wiring

With Spring Boot, explicit `@Bean` methods keep `core`, `port` and `service`
free of annotations:

```java
@SpringBootApplication(scanBasePackages = "com.acme.billing.config")
public class BillingApplication {
    public static void main(String[] args) {
        SpringApplication.run(BillingApplication.class, args);
    }
}

@Configuration
public class BillingWiring {

    @Bean
    BigQuery bigQuery() {
        return BigQueryOptions.getDefaultInstance().getService();
    }

    @Bean
    OrderRepository orderRepository(BigQuery bigQuery, BillingProperties props) {
        return new BigQueryOrderRepository(bigQuery, props.ordersTable());
    }

    @Bean
    InvoiceService invoiceService(OrderRepository orders, InvoiceSender sender) {
        return new InvoiceService(orders, sender, Clock.systemUTC());
    }
}
```

Controllers in `adapter/in/web` are registered as beans in the wiring too (or
the scan is widened to `adapter.in`). Without a framework (a job, a CLI), the
same wiring is a `main` method building the graph by hand — still one place.

## Tests

- `core`: plain unit tests, no fakes needed (pure functions).
- `service`: real service + **in-memory fakes** of the ports in
  `src/test/java/.../fake/`. Prefer fakes to Mockito: they check state, survive
  refactors, and are reused across tests.
- `adapter/out`: integration tests against an emulator or Testcontainers, few
  and tagged.
- Conventions (naming, AssertJ, given/when/then): `java-unit-test-given-when-then`.

Enforce the dependency rule with ArchUnit (`com.tngtech.archunit:archunit-junit5`):

```java
@AnalyzeClasses(packages = "com.acme.billing", importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

    @ArchTest
    static final ArchRule coreIsPureJava = noClasses().that().resideInAPackage("..core..")
            .should().dependOnClassesThat().resideOutsideOfPackages("..core..", "java..");

    @ArchTest
    static final ArchRule onlyConfigKnowsAdapters = noClasses()
            .that().resideOutsideOfPackages("..adapter..", "..config..")
            .should().dependOnClassesThat().resideInAPackage("..adapter..");
}
```

## Don't

- One interface per class "for testability": only driven ports get one.
- SDK types or framework annotations in `core`, `port` or `service`.
- An adapter calling another adapter; a service building its own client.
- A `utils` package that every layer imports.
- In-memory adapters in `src/main` unless a real `local` profile uses them.
