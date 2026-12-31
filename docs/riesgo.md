# Riesgo y liquidaciones en v0.5.0

Cada custodia crea un [RiskEngine](../src/modules/RiskEngine.sol) de solo lectura. El mercado consulta ese mismo motor al liquidar. El préstamo se identifica por el par formado por la dirección del mercado y el ID. Las reglas se aplican al mercado de referencia y a los [perfiles externos](./mercados.md).

## Leer la posición

Consulta `riskEngine()` en la custodia y llama a [preview(id)](../src/interface/IRiskEngine.sol) en la dirección devuelta. Usa el mismo bloque para combinar la respuesta con `loan(id)`, `liquidationsPaused()` y los saldos. Se exige un préstamo activo, activos habilitados y un precio vigente. En mercados externos el precio y la fecha deben coincidir con las fuentes. Una pausa conserva las consultas.

En las fórmulas, D es principal más interés entero proyectado, C la garantía bloqueada, P el precio de una garantía entera en unidades mínimas de deuda y U las unidades mínimas de una garantía. L es el umbral de liquidación, M el LTV máximo de apertura y B la prima, en puntos básicos.

| Campo de la vista | Interpretación |
| --- | --- |
| `debt`, `price` | D y P en el bloque consultado. |
| `healthBps` | `floor(C × P × L / (D × U))`. La pantalla limita el resultado a 1 000 000 000. La igualdad en 10 000 es solvente. |
| `minimumSafePrice` | `ceil(D × U × 10 000 / (C × L))`. Es el primer precio entero que evita la liquidación en ese bloque. |
| `requiredCollateral` | `ceil(D × U × 10 000 / (P × M))`. Una reducción debe dejar al menos esa garantía. |
| `repaid`, `seized` | Débito del liquidador y garantía que recibirá. Ambos son cero en una posición sana. |
| `badDebt`, `returnedCollateral` | Baja bruta y sobrante liberado al titular. Solo pueden ser positivos al cerrar. |
| `remainingDebt` | D si no hay liquidación, D menos el pago si es parcial y cero si hay cierre. |

Se decide con desigualdades enteras exactas. El indicador redondeado facilita la lectura. El concepto de factor de salud también se describe en la [documentación de Aave](https://aave.com/help/borrowing/liquidations). Los límites y la política de ejecución que siguen corresponden a Veyra.

## Ajustar la garantía

El titular usa `addCollateral(id, amount)` para bloquear garantía desde su disponible y `removeCollateral(id, amount)` para devolverla a su disponible. Ambos importes deben ser positivos. Las operaciones conservan el principal, la tasa, el tiempo de apertura y el resto de intereses. El evento `CollateralChanged` registra el sentido y el bloqueo posterior. La retirada a cartera sigue la vía independiente de EC-01.

Añadir garantía y amortizar siguen disponibles con una fuente caída o con aperturas o liquidaciones suspendidas. Reducir el bloqueo exige precio vigente, ambas pausas desactivadas y cumplimiento del LTV de apertura sobre la deuda actual. El cambio actualiza los prefijos de valoración que incluyen la posición, aunque aún falten lotes. La reserva no cubre una pérdida hasta el cierre que la realiza.

## Ejecutar una liquidación

Cualquier cuenta distinta del prestatario puede pagar con su disponible de deuda. Las dos entradas ejecutan la misma política. `liquidate(id)` acepta las condiciones del bloque. Con `liquidateBounded(id, maxRepayment, minSeized, deadline)` la transacción revierte si cuesta más, entrega menos o se ejecuta después del segundo Unix indicado. La igualdad en esos tres límites es válida. La cotización previa no reserva fondos ni congela una modalidad de liquidación.

1. Si `D × U × 10 000 ≤ C × P × L`, no se liquida. En otro caso se evalúa el pago de `R = floor(D / 2)` y la entrega de `G = ceil(R × U × (10 000 + B) / (P × 10 000))`.
2. **Parcial obligatoria.** La garantía cubre la deuda con prima, D alcanza dos tokens enteros de deuda, G es menor que C y la posición residual cumple `(D − R) × U × 10 000 ≤ (C − G) × P × L`. Se cobran R y se adjudican G. El mismo ID conserva la deuda restante, su resto fraccionario, las condiciones originales y la garantía restante. Se emite `PartiallyLiquidated`. No hay baja, liberación al titular ni consumo de reserva. Otra ejecución exige un nuevo incumplimiento, por ejemplo por intereses o por otra caída del precio.
3. **Cierre total.** Si falla alguna condición de la parcial se cobra como máximo la deuda, limitada por la recuperación de toda la garantía con prima de EC-07. El sobrante vuelve al prestatario. Si falta deuda por cobrar se aplica la reserva y el fondo absorbe el exceso. Se emite `Liquidated` y, si corresponde, `LossSettled`.
4. En ambos caminos el interés se paga antes que el principal. La transacción actualiza caja, disponibles, garantía bloqueada, principal agregado, peso anual y las ventanas válidas. Si falla cualquier comprobación, revierte todo.

### Ejemplo de referencia

Con 1 MockETH y 1 600 MockUSD de deuda, un precio de 2 000 sitúa la salud en 9 375. El liquidador paga 800 y recibe 0,42 MockETH. Quedan 800 de deuda y 0,58 MockETH con un valor de 1 160. El umbral permite una deuda de hasta 870. Si el primer precio fuera 1 750, pagar la mitad dejaría una posición aún liquidable. En ese caso el cierre cobra 1 600, entrega 0,96 al liquidador y devuelve 0,04 al prestatario. [Pruebas de ambos recorridos](../test/integration/RiskLifecycle.t.sol)

## Pausas e incidencias

| Acción | Pausa de aperturas | Pausa de liquidaciones |
| --- | --- | --- |
| Abrir, cotizar tasa o retirar garantía bloqueada | Bloqueada | Bloqueada |
| Liquidar a precio vigente | Permitida | Bloqueada |
| Amortizar, añadir garantía, consultar riesgo a precio vigente | Permitida | Permitida |

El guardián y el administrador pueden activar cualquiera de las pausas. Solo el administrador puede reanudar. Las llamadas `pauseOpenings()`, `resumeOpenings()` y `setLiquidationsPaused(bool)` mantienen dos indicadores independientes. Al reanudar uno comprueba también el otro. Si se sospecha un dato erróneo, suspende las liquidaciones, revisa las fuentes y concilia los saldos antes de reanudarlas. Los intereses se siguen acumulando durante la pausa. Los movimientos del fondo con deuda viva siguen sujetos al precio y a la preparación de la cartera.

## Ensayo y operación local

```sh
python script/verify/risk.py
```

El ensayo crea un Anvil efímero. Prueba rescate, pausas, límites, liquidación parcial, un segundo choque, reserva, pérdida y devolución con precio caducado. El informe está en `cache/risk/report.json`.

Sobre una instancia v0.5.0 con un préstamo abierto, estos comandos solo leen el estado

```sh
python script/ops/monitor.py --home ../veyra-050 --port 8545
python script/ops/liquidation.py --home ../veyra-050 --port 8545 --loan-id 1
```

El monitor identifica las posiciones con salud de 10 000 a 10 999 y las que incumplen el umbral. Reconstruye la cotización de cada posición y contrasta una por cada tipo de decisión con el motor. Los escenarios aplican caídas simultáneas del 10 %, 20 % y 40 % al precio del bloque, redondeando hacia abajo con un mínimo de una unidad. Calculan el deterioro estimado y su cobertura con deuda y reserva constantes. Las proyecciones desaparecen si el precio deja de ser utilizable. Las posiciones elegibles siguen visibles durante una pausa.

El [operador local](../script/ops/liquidation.py) solo envía una transacción si se indican `--execute`, `--actor` con un rol del manifiesto, `--max-repayment`, `--min-seized` y `--deadline` con límites positivos en unidades mínimas y segundos Unix. Primero comprueba el manifiesto y simula la llamada al bloque pendiente. El operador comprueba el recibo. Revisa los saldos del bloque confirmado con el monitor. [Ejemplo reproducible con una cuenta de prueba](../script/verify/risk.py)

La simulación no demuestra disponibilidad de liquidadores, rentabilidad tras gas, profundidad de mercado ni comportamiento de fuentes reales. Los mínimos de dos tokens y la fracción del 50 % son decisiones de la simulación. Antes de plantear un activo real habría que calibrar estos valores y auditar la integración.
