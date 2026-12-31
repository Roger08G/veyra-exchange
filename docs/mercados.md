# Mercados externos en v0.5.0

Cada despliegue tiene su propia custodia, sus permisos, un fondo, una reserva, una cola, suscripciones y préstamos. Una cuenta puede tener un préstamo activo **por mercado**. Ni la garantía ni las pérdidas se comparten entre instancias. Los permisos ERC-20 se conceden a la dirección de la custodia elegida.

| Modalidad | Custodia | Precio | Inicio |
| --- | --- | --- | --- |
| Referencia | [Veyra](../src/core/Veyra.sol) | El publicador local llama a `publishPrice` | [Instancia privada](./operacion.md) |
| Activos existentes | [ConfiguredVeyra](../src/core/ConfiguredVeyra.sol) | [Adaptador](../src/oracles/ChainlinkOracle.sol) de una o dos fuentes | [Perfil JSON](../script/deploy/market.example.json) |

Cada modalidad crea su propio [motor de riesgo y liquidaciones](./riesgo.md). En el perfil externo, los dos tokens enteros mínimos para dividir una ejecución se expresan como `2 × 10^d` unidades de deuda. Las garantías se ajustan en unidades del activo de garantía.

Ambas modalidades usan [MarketCore](../src/core/MarketCore.sol) y las ocho [cadenas económicas](./economic.md). El perfil se valida al construir el mercado y queda fijo. Cambiar tokens, roles, límites, fuentes o red exige otro despliegue. Los saldos y préstamos anteriores se mantienen en el contrato original.

## Ensayo reproducible

Con Foundry 1.8.3 y Python 3.10 o superior, ejecuta desde la raíz del proyecto

```sh
python script/verify/external_market.py
```

El [ensayo](../script/verify/external_market.py) inicia un Anvil efímero en un puerto libre y despliega dos activos y dos fuentes de prueba antes de ejecutar el despliegue configurado. Abre un préstamo, modifica la cotización del token de deuda, sincroniza, simula indisponibilidad, amortiza, liquida y comprueba la custodia. Guarda recibos, parámetros y diagnóstico en `cache/external/report.json`. Las direcciones del informe dejan de estar operativas al cerrar el nodo.

## Abrir un mercado en otro Anvil local

1. Usa un Anvil con ID 31337, autominado activo, al menos seis cuentas locales y los contratos ERC-20 y feeds ya desplegados. Conserva el nodo durante la operación. Evita mezclarlo con el directorio de una instancia de referencia.
2. Copia [market.example.json](../script/deploy/market.example.json) como `../mi-mercado.json`. Sustituye las cuatro direcciones, verifica las unidades y ajusta límites y cuentas. Los índices de `accounts` seleccionan cuentas distintas de `eth_accounts`. El desplegador paga la creación y `payer` mantiene la valoración. El administrador habilita activos y reanuda aperturas, el guardián puede pausarlas y la tesorería retira ingresos.
3. Ejecuta los comandos siguientes con un directorio de destino nuevo. El primer comando despliega la custodia, su motor de riesgo y su adaptador, contrasta los parámetros y graba `instance.json` con direcciones, roles, bloque, recibo y huellas del código. El segundo comprueba el mercado en un mismo bloque. El tercero puede mantenerse en otra terminal mientras el nodo esté activo.

```sh
python script/deploy/external.py --profile ../mi-mercado.json --home ../mercado-a --port 8545
python script/ops/monitor.py --home ../mercado-a --port 8545
python script/ops/sync_portfolio.py --home ../mercado-a --port 8545 --watch 5
```

El despliegue usa RPC en `127.0.0.1` y cuentas desbloqueadas de Anvil. El manifiesto identifica el mercado, pero no contiene una copia del estado del nodo. Para conservarlo, guarda el estado del Anvil que administra los contratos externos. El ciclo `instance.py init/start` y su ensayo de recuperación gestionan el mercado de referencia. Para un segundo mercado en el mismo nodo utiliza otro perfil y otro directorio.

## Unidades y configuración

Los nombres `usd()` y `eth()` conservan la ABI original. Devuelven las direcciones de deuda y garantía, respectivamente. Comprueba también `debtDecimals()` y `collateralDecimals()`. Los importes contables son enteros en las unidades mínimas del token correspondiente.

| Campo | Restricción o significado |
| --- | --- |
| `pair` | Dos contratos distintos con `decimals()` entre 6 y 18, coincidentes con el perfil. |
| `loanCap`, `marketCap` | Principal por préstamo y agregado en unidades mínimas de deuda. Desde una unidad mínima hasta 100 000 y 1 000 000 de tokens, respectivamente. El primero no supera al segundo. |
| `maxActive` | Entre 1 y 1 000 posiciones. |
| `kink`, `utilizationCap` | Punto de cambio de la curva y máximo de utilización, con `0 < kink < utilizationCap ≤ 9 000`. |
| `baseRate`, `maxRate` | Tasa simple anual positiva, base menor o igual al máximo de hasta 1 400 puntos básicos. |
| `maxLtv`, `liquidationLtv`, `bonus` | `0 < maxLtv < liquidationLtv`, bono entre 0 y 10 000. Se exige `liquidationLtv × (10 000 + bonus) < 10 000²`. |
| `reserveBps` | Fracción de la comisión de apertura para la reserva, de 0 a 10 000 puntos básicos. |
| `maxAge` | Antigüedad admitida por fuente, de 1 a 86 400 segundos, inclusive. |
| `minPrice`, `maxPrice` | Límites inclusivos positivos y ordenados del precio final en unidades mínimas de deuda por una garantía entera. |

Un punto básico equivale al 0,01 %. El plan cuesta diez tokens de deuda por 30 días. Mantiene las comisiones básicas y de pago de EC-03. `planTerms` indica la tasa base del perfil y `quoteRate` la tasa que corresponde al importe solicitado. Usa `openLoanBounded` para imponer un máximo al ejecutar. La reserva se calcula sobre la comisión cobrada.

## Fuentes de precio

El adaptador lee `decimals` y `latestRoundData` de la [interfaz AggregatorV3](https://docs.chain.link/data-feeds/api-reference). La identidad económica, la orientación de cada par y la frecuencia de publicación deben comprobarse al elegir los contratos. El código puede verificar direcciones, red, decimales y validez de los datos. Estos controles por sí solos no certifican el significado de un feed.

- **Directo.** `collateralFeed` debe indicar deuda por una garantía entera. Usa la dirección cero para `debtFeed` y 0 para `debtFeedDecimals`.
- **Cruzado.** Ambas fuentes deben usar la misma moneda de referencia. El numerador valora una garantía y el denominador una unidad de deuda. Si una garantía vale 2 000 y una deuda vale 2, el precio es 1 000 tokens de deuda por garantía.

Para respuestas enteras A y B, decimales de fuente a y b, y d decimales de deuda, el resultado es `floor(A × 10^(d+b) / (B × 10^a))`. En modo directo B vale 1 y b vale 0. Se divide una sola vez. Las respuestas deben encontrarse entre 1 y 2¹²⁸ − 1 y las precisiones entre 0 y 18. El adaptador exige identificador positivo, `answeredInRound ≥ roundId`, e inicio y actualización positivos, ordenados y sin fechas futuras. Este subconjunto estricto puede excluir implementaciones que omitan esos campos. Cada fuente debe seguir vigente. La marca temporal del par es la más antigua de las dos.

`oracle()` identifica el adaptador. Cualquier cuenta puede ejecutar `refreshPrice()` con la observación actual. Se rechazan retrocesos de la marca temporal efectiva. Repetir la lectura conserva el instante de origen. Un cambio de valor invalida las dos ventanas de cartera. Una marca nueva con el mismo valor conserva su trabajo. `publishPrice` revierte siempre en esta modalidad.

## Operación ante incidencias

- Si el monitor muestra `oracle_refresh_required`, ejecuta el sincronizador. Actualiza el precio y prepara las ventanas necesarias en lotes de hasta 64 posiciones. Comprueba que `portfolio.ready` sea verdadero.
- Con `oracle_read_failed`, revisa las dos fuentes, las cotas, la red y la antigüedad. Una apertura, una cotización de tasa, una liquidación o una operación sobre participaciones con préstamos activos requieren que el precio y el instante registrados coincidan con el adaptador. Las vistas de patrimonio y riesgo pueden mostrar la última valoración, así que consulta también el monitor. Sin precio vigente se omite la lista de posiciones liquidables.
- Las devoluciones, la cancelación de solicitudes y las retiradas de disponible siguen funcionando durante una caída de los feeds si los tokens continúan operativos. Una alteración de los decimales de un token requiere revisar el activo. El contrato rechaza operaciones que dependan de su precisión.
- El monitor coteja el bytecode de los contratos con el manifiesto. Un proxy puede cambiar de implementación conservando el mismo bytecode. Revisa por separado gobierno, permisos, pausas, listas de bloqueo, calidad de las fuentes y actualizaciones de contratos.

## Límites

Se admiten transferencias [ERC-20](https://eips.ethereum.org/EIPS/eip-20) exactas y tokens que omitan el valor de retorno pero muevan exactamente el importe. Se rechaza un retorno falso o mal formado y cualquier diferencia en origen o destino. Los activos con rebases, comisiones de transferencia o saldos no fiables quedan fuera del perfil admitido. Las pruebas utilizan contratos locales. Esta versión carece de certificación de feeds reales, control del secuenciador de una L2 y auditoría independiente. Mantén la simulación aislada de fondos reales.
