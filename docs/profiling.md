# Profiling del dataset TPC-H SF1

Fuente: `SNOWFLAKE_SAMPLE_DATA.TPCH_SF1` (share de solo lectura).
Queries: [`tpch_medallion/analyses/profiling_tpch.sql`](../tpch_medallion/analyses/profiling_tpch.sql).
Ejecutado con el rol `transformer` sobre el warehouse `transforming_wh` (XS).

## Resultados

### Volumen

| Tabla | Filas |
|---|---:|
| region | 5 |
| nation | 25 |
| customer | 150.000 |
| supplier | 10.000 |
| part | 200.000 |
| partsupp | 800.000 |
| orders | 1.500.000 |
| lineitem | 6.001.215 |

### Calidad

- **Claves primarias**: sin duplicados en `orders`, `customer`, `lineitem` (`l_orderkey` + `l_linenumber`) ni `partsupp` (`ps_partkey` + `ps_suppkey`).
- **Textos**: sin espacios sobrantes en los campos revisados.
- **Clientes sin pedidos**: 50.004 de 150.000 (~1/3), coherente con el diseño del benchmark.

### Fechas

| Campo | Mínimo | Máximo |
|---|---|---|
| `o_orderdate` | 1992-01-01 | 1998-08-02 |
| `l_shipdate` | 1992-01-02 | 1998-12-01 |
| `l_receiptdate` | 1992-01-04 | 1998-12-31 |

### Códigos

| Campo | Valores | Distribución |
|---|---|---|
| `o_orderstatus` | F, O, P | F 729.413 · O 732.044 · P 38.543 |
| `o_orderpriority` | 1-URGENT, 2-HIGH, 3-MEDIUM, 4-NOT SPECIFIED, 5-LOW | ~300.000 cada uno |
| `l_returnflag` × `l_linestatus` | A-F, N-F, N-O, R-F | A-F 1.478.493 · N-F 38.854 · N-O 3.004.998 · R-F 1.478.870 |
| `l_shipmode` | AIR, FOB, MAIL, RAIL, REG AIR, SHIP, TRUCK | ~857.000 cada uno |
| `c_mktsegment` | AUTOMOBILE, BUILDING, FURNITURE, HOUSEHOLD, MACHINERY | ~30.000 cada uno |

### Campos compuestos

- `p_type`: tres palabras (p. ej. `ECONOMY ANODIZED STEEL`, `SMALL POLISHED NICKEL`) → clase, acabado y material.
- `p_container`: dos palabras (p. ej. `JUMBO CAN`, `MED DRUM`) → tamaño y tipo de envase.
- `o_orderpriority`: número + etiqueta (`1-URGENT`) → rango numérico y descripción.

## Conclusiones para el diseño

1. **El dataset es sintético y está limpio**: sin duplicados, sin espacios sobrantes. Silver no resuelve problemas de calidad, sino de **usabilidad y semántica**: nombres crípticos (`c_`, `o_`, `l_`), códigos de una letra, campos compuestos y métricas sin calcular. No se inventan problemas de calidad.
2. **Los tests de unicidad se mantienen** aunque hoy no haya duplicados: documentan el grain y protegen frente a cambios futuros de la fuente.
3. **Decodificación vía seeds**: `o_orderstatus`, `l_returnflag` y `l_linestatus` tienen pocos valores estables → tablas de mapeo versionadas, no `case` repetidos.
4. **Descomposición en Silver**: `p_type`, `p_container` y `o_orderpriority` se separan en atributos para poder filtrar y agrupar en el BI.
5. **`dim_date`**: rango 1992-01-01 a 1998-12-31, que cubre fecha de pedido, envío, compromiso y recepción.
6. **Clientes sin pedidos**: `dim_customer` se construye desde clientes, no desde pedidos, para no perder un tercio de la base (útil para preguntas de clientes inactivos).
7. **Combinaciones de estado de línea**: `R` y `A` solo aparecen con `l_linestatus = F` → candidata a test de regla de negocio.

## Pendiente de verificar

- Que `p_type` tenga siempre 3 palabras y `p_container` siempre 2 (query de conteo de palabras).
- Valores de `l_shipinstruct`.
- Reglas de TPC-H: `o_totalprice` = suma de líneas con descuento e impuesto; `o_orderstatus` coherente con el `l_linestatus` de sus líneas.
