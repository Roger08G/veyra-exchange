# Pruebas y criterios de aceptación

## Gestión del riesgo y liquidaciones

El [ensayo de riesgo](../script/verify/risk.py) se ejecuta con `python script/verify/risk.py` y guarda 40 comprobaciones en `cache/risk/report.json`, incluidas las de despliegue. Cubre riesgo próximo al umbral, escenarios de estrés, permisos de pausa, rescate, pago parcial con límites, nueva caída con pérdida y amortización con precio caducado. El [monitor](../script/ops/monitor.py) contrasta el cálculo independiente de la cartera con ejemplos del motor en el mismo bloque.

| Alcance | Evidencia |
| --- | --- |
| EC-04 y EC-05 | [Cambios de garantía en ambas ventanas y lotes incompletos](../test/integration/RiskLifecycle.t.sol). |
| EC-05 y EC-07 | [Pausas, fuente caída y límites](../test/security/RiskControls.t.sol) y [política de cierre con redondeos y cantidades extremas](../test/validation/LiquidationPolicy.t.sol). |
| EC-06 y EC-07 | [Modelo independiente de saldos, intereses y operaciones sucesivas](../test/invariant/Accounting.t.sol). |

## Activos externos, oráculos y perfiles

La ejecución de v0.5.0 con semilla `0x7665797261` incluye 183 pruebas de Forge en 36 suites. Se mantienen los escenarios de referencia descritos a continuación.

| Alcance | Evidencia |
| --- | --- |
| EC-01, EC-02, EC-03 y EC-08 | [Transferencias exactas y retorno opcional](../test/security/ExternalAsset.t.sol) y [pagos, suscripción, reserva y tesorería con 18 decimales](../test/integration/ExternalMarket.t.sol). |
| EC-04, EC-05, EC-06 y EC-07 | [Cartera al máximo de exposición](../test/integration/ExternalMarket.t.sol) con 120 segundos verificados individualmente, límites por mercado, liquidación estricta, garantía de 8 decimales y aislamiento. |
| Precio y configuración | [Validación de parámetros y escalas](../test/validation/MarketProfiles.t.sol), [indisponibilidad, caducidad, cambios de red y cola](../test/security/ExternalOracle.t.sol). |
| Operación | `python script/verify/external_market.py` realiza 17 comprobaciones en Anvil. [Despliegue, monitor y sincronización](./mercados.md). El [control de ABI](../script/verify/market_abi.py) verifica 27 funciones mutables por custodia y ninguna en el adaptador o en el motor de riesgo. La modalidad externa sustituye la publicación manual por `refreshPrice`. |

## Referencia local

Las suites de Foundry ejercitan la custodia, los módulos y los dos tokens de prueba. El [recorrido de integración](../test/integration/MarketLifecycle.t.sol) y el [ejecutor de Anvil](../script/verify/acceptance.py) verifican los escenarios siguientes. Las fichas del [índice económico](./economic.md) definen los resultados con los que se compara cada operación.

**Pruebas por operación.** Usar unidades mínimas y comparar el estado anterior y posterior. Incluir ambos tokens, saldo exacto y una unidad menos, comisión redondeada a cero, instante exacto de caducidad, precio justo en el umbral y precio caducado. Ante un fallo deben conservarse custodia, saldos, deuda, participaciones e ingresos del intento. Los casos de funciones excluidas verifican la ausencia de movimientos por esa vía.

**Pruebas de secuencias.** Alternar depósitos, pagos, cuotas, aportaciones, préstamos, devoluciones, liquidaciones y retiradas de tesorería entre actores distintos. Después de cada operación conciliar los balances ERC-20 con las partidas internas, sumar las participaciones individuales y valorar el patrimonio al mismo instante. Comparar con un cálculo independiente en enteros. Incluir una transferencia directa, una retirada sin caja suficiente y dos actualizaciones del interés que, juntas, cubran el mismo intervalo que una sola.

**Escenario de aceptación en Anvil.** Usar la configuración de referencia. Los importes se expresan en tokens legibles. Las aserciones usan enteros con 6 o 18 decimales. Depositar 5 000 MockUSD por proveedor, 100 por el emisor del pago, 10 por el suscriptor, 70 por el primer prestatario y 600 por el liquidador. Cada prestatario deposita también 1 MockETH. Usar cuentas distintas y agrupar en un mismo bloque las operaciones que el escenario sitúa en el mismo instante.

1. Dos proveedores aportan 5 000 MockUSD cada uno al fondo vacío. Cada uno recibe 5 000 participaciones. En cuentas distintas, un usuario básico paga un bruto de 100 MockUSD. El destinatario recibe 99,80 y la tesorería registra 0,20. Otra cuenta contrata el plan de pago por 10 MockUSD. Al consultar el instante exacto del vencimiento se debe obtener el básico si no ha renovado.
2. En el mismo instante inicial, dos prestatarios básicos abren sendos préstamos de 1 000 MockUSD contra 1 MockETH cada uno, al precio de 2 000. Cada uno recibe 990, queda con 1 000 de principal y genera 10 de comisión, de los que 2 van a reserva y 8 a ingresos. La caja del fondo queda en 8 000. Registrar el tiempo de ese bloque como t₀. El precio publicado debe seguir vigente en él.
3. A t₀ + 182 días y 12 horas, el primero devuelve 540. Cubre 40 de intereses y reduce el principal a 500. A t₀ + 365 días devuelve 520, cierra con deuda cero y recupera 1 MockETH en su disponible.
4. En el mismo bloque, tras devolver, actualizar el precio a 630. El segundo préstamo debe 1 080. Su recuperación es 600 y el deterioro bruto es 480. La reserva de 4 cubre parte de la pérdida y deja 476 a cargo del fondo. El patrimonio ya vale 9 664. Un tercero entrega 600 y recibe 1 MockETH. Tras liquidar hay 9 664 de caja y patrimonio, reserva cero y 10 000 participaciones. Cada proveedor reembolsa 5 000 por 4 832 de disponible interno.
5. Antes de las retiradas externas, la custodia conserva 10 780 MockUSD y 2 MockETH. En MockUSD, los disponibles son 4 832 para cada proveedor, 990 para el segundo prestatario y 99,80 para el destinatario del pago. En MockETH, el primer prestatario y el liquidador tienen 1 cada uno. El resto de disponibles, caja, deuda, bloqueos y suministro de participaciones están a cero. La tesorería retira los 26,20 MockUSD retenidos hasta ese momento.
6. Todos esos titulares tienen plan básico. Cada proveedor retira 4 832 brutos y recibe 4 827,168 MockUSD en su cartera. El segundo prestatario recibe 989,01 y el destinatario del pago recibe 99,7002 al retirar sus respectivos brutos. El primer prestatario y el liquidador reciben 0,999 MockETH cada uno. Quedan retenidos 10,7538 MockUSD y 0,002 MockETH por las retiradas. La tesorería retira esas dos partidas íntegras. Comprobar que ambos balances ERC-20 de la custodia y todos los disponibles e ingresos retenidos quedan en cero.

**Liquidación con sobrante en una instancia limpia.** Un proveedor aporta 2 000 MockUSD, un tercero deposita otros 1 600 y un prestatario básico deposita 1 MockETH. Publicar un precio de 3 000 y abrir por 1 600 MockUSD. El prestatario recibe 1 584 y se reparten 16 de comisión entre 12,8 de ingresos y 3,2 de reserva. Dentro del mismo bloque, después de abrir, publicar un precio de 1 750 y liquidar. La deuda de 1 600 supera el umbral de 1 312,50 y un pago de la mitad sigue dejando la posición liquidable. El liquidador aporta 1 600 y recibe 0,96 MockETH, incluida la prima. El prestatario recupera 0,04 MockETH. La caja queda en 2 000 y la pérdida es cero.

**Casos de integración que el recorrido principal no cubre por sí solo**

| Preparación | Resultado esperado |
| --- | --- |
| Pagar 100 MockUSD con plan de pago vigente. Repetir con saldo suficiente en el segundo exacto de su caducidad, sin renovación. | El destinatario recibe 99,95 y después 99,80. Se reconocen comisiones de 0,05 y 0,20 respectivamente. |
| Contratar en el día 0, renovar en el día 29 y volver a renovar en el día 61. | Se cobran tres cuotas de 10 MockUSD. Los periodos son [0, 30), [30, 60) y [61, 91) días. Durante [60, 61) rige el básico. |
| Abrir por 1 000 con plan de pago, 2 000 de caja inicial, cobertura y saldo para la cuota. Dejar caducar el plan y consultar la deuda a los 365 días sin devoluciones. | La comisión es 5, de los que 1 va a reserva. El neto es 995 y la deuda final 1 080 al 8 %. La cuota se contabiliza por separado. |
| En el mismo instante, con 1 MockETH a 2 000 y caja suficiente, probar principal de 1 200 y de 1 200,000001 en aperturas independientes. Para la primera posición refrescar el precio a 1 600 y después a 1 599,999999. | Se admite la primera apertura y se rechaza la segunda. Con deuda 1 200, la primera publicación deja la posición justo en el umbral de liquidación y la segunda permite una parcial que deja 600 de deuda y conserva el ID. |
| Probar un precio de 3 600 y 3 601 segundos de antigüedad. Intentar abrir o liquidar una posición que cumpla el resto de condiciones y devolver una deuda activa. | El precio supera la comprobación de vigencia a los 3 600. A los 3 601 se rechazan la apertura y la liquidación. La devolución sigue disponible. |
| Enviar 1 MockUSD directamente a la custodia y después depositar 2 por el flujo de EC-01 en una instancia vacía. | La custodia tiene 3, el disponible es 2, el excedente directo es 1 y caja e ingresos son cero. El resultado esperado se calcula con el envío conocido. |
| Abrir dos préstamos básicos por 10 unidades mínimas de MockUSD cada uno desde un fondo de 40 unidades, con garantía suficiente. Proyectar H sin pagos al cabo de un año y de dos. | Al año cada interés es 0,8 unidades teóricas y cero enteras, por lo que H es 40. A los dos años cada préstamo aporta una unidad entera de interés y H es 42. |
| Abrir, cerrar y volver a abrir desde la misma cuenta. Intentar devolver o liquidar usando el primer ID. | La segunda apertura tiene otro ID. El intento sobre el primero revierte sin modificar la nueva deuda. |

Los casos de fronteras aritméticas con tarifas fuera del perfil, estados preparados inconsistentes y operaciones excluidas se verifican por separado de los recorridos alcanzables. Un caso documentado pasa a estar cubierto cuando existe una prueba ejecutable que comprueba su resultado.

## Solvencia y liquidez

`python script/verify/solvency.py` despliega un mercado independiente. Dos proveedores aportan 150 y 50. Al abrir por 100 contra 1 MockETH se retienen 0,8 y se reservan 0,2. Ambos solicitan salir. La primera petición supera la caja. Con 32 transacciones y 37 comprobaciones se verifica que fallan la ejecución sin fondos, la salida directa y una nueva apertura. Con precio de 52,5 se recuperan 50 y H vale 150,2 antes y después de liquidar. Tras una recapitalización voluntaria de 10, un tercero procesa ambos turnos por 120,15 y 40,05. Se concilian las custodias y se cierra el contador de pérdidas al salir el último proveedor. [Informe reproducible](../script/verify/solvency.py)

| Dominio | Prueba de regresión | Resultado comprobado |
| --- | --- | --- |
| EC-03 y EC-05 | `AdmissionTest` | Límite individual y agregado, techo de utilización, cotización protegida, tasa fija e ingresos separados. |
| EC-04, EC-06 y EC-07 | `ImpairmentTest` | Cobertura compartida, recuperación del precio y de deuda, pérdidas realizadas, reposición y valoración antes y después del cierre. |
| EC-04 | `RedemptionTest` | Orden de ejecución, cancelaciones, precio caducado, redondeo a cero y conservación de participaciones. |

[Casos de solvencia](../test/regression/Solvency.t.sol) · [Modelo contable independiente](../test/support/EconomicHandler.sol)

## Contabilidad agregada y escalabilidad

La [regresión de cartera](../test/regression/Portfolio.t.sol) contrasta los 120 segundos de dos ventanas consecutivas con la suma individual, incluido el instante en que una deuda supera su recuperación. Se prueban las fronteras entre palabras empaquetadas, exposición máxima, precios repetidos y distintos, huecos por cierre, cambios entre lotes, restos, reversiones y reapertura. El [modelo independiente](../test/support/EconomicHandler.sol) comprueba además el principal agregado, el peso anual, las deudas y el deterioro tras secuencias de acciones y sincronizaciones parciales.

```sh
forge build --sizes
forge test -vvv --color never --fuzz-seed 0x7665797261 > cache/tests.log
python script/verify/scaling.py cache/tests.log
python script/verify/capacity.py
```

El [control de escalabilidad](../script/verify/scaling.py) exige mediciones para 1, 10, 99, 100, 999 y 1 000 préstamos activos, incluido un historial de 100 cierres. Falla si las lecturas, aportaciones o reembolsos con la ventana lista se separan en más de 1 000 unidades de gas entre tamaños. Aplica la misma tolerancia entre la apertura 100 y la 1 000. La CI conserva `cache/scaling.json`. El informe de Anvil registra el coste total y máximo por lote de la preparación.

## Suites de Foundry

| Directorio | Qué debe demostrar | Caso representativo |
| --- | --- | --- |
| `test/unit/` | La regla de un solo módulo con entradas de frontera. El fuzzing de importes y tiempos compara el resultado con un cálculo independiente. | EC-06 / INV-01 / CL-05 conserva el resto fraccionario de un préstamo. |
| `test/sanity/` | Una instancia recién desplegada tiene los roles, direcciones, tokens y parámetros previstos, y responde por su interfaz pública. | Verificar el estado inicial y completar un depósito y una retirada mínima comprobando la cartera y la custodia. |
| `test/integration/` | Una operación o secuencia cruza módulos reales usando actores separados. Comprobar partidas, eventos, custodia y efectos ante fallo. | Abrir, devolver un préstamo y liquidar otro en el recorrido principal. Comprobar por separado el cierre con sobrante. |
| `test/regression/` | Una secuencia fija conserva un resultado conocido. Cada defecto corregido incorpora la entrada mínima, el resultado esperado y su referencia económica. | Fijar como caso inicial dos préstamos pequeños cuyos intereses fraccionarios no se pueden sumar para aumentar el patrimonio. |
| `test/security/` | Cada permiso admite al actor correcto y rechaza al incorrecto. La custodia conserva su respaldo ante fallos de interacción. | Probar una retirada de ingresos como administrador (EC-08 / INV-09 / CL-37) y la reversión completa de una salida ERC-20 fallida. |
| `test/invariant/` | Tras secuencias de varios actores, las partidas concilian por token, el suministro coincide con las participaciones y el patrimonio cuadra al tiempo observado. | Alternar préstamos, pagos, devoluciones, gestión de cola, aportes voluntarios y liquidaciones. El modelo de referencia lleva los excedentes directos y las deudas por separado. |
| `test/validation/` | Casos dirigidos de las ocho fichas y fallos de actualización inducidos en estados sintéticos. | [Cuentas, pagos, planes e ingresos](./validacion/cuentas.md) y [fondo, crédito y liquidaciones](./validacion/credito.md). |
| `test/performance/` | Medir gas por operación, tamaño desplegado y coste de la valoración al crecer el mercado. | Comparar el gas de aportar y reembolsar con distinto número de préstamos activos y con historiales cerrados de diferente longitud. |

Las suites comparten en `test/support/` las cuentas, el despliegue, los importes de referencia y las rutinas de conciliación. El modelo esperado parte de las fichas y usa aritmética independiente del contrato. Los dobles de tokens se reservan a las pruebas que comprueban transferencias fallidas o inexactas. La integración ordinaria utiliza los dos mocks del despliegue.

Registrar para cada caso la referencia `EC / INV / CL`, el nombre de la prueba y la aserción observable. Una prueba de autorización debe distinguir el rechazo por identidad del rechazo por saldo, precio o estado: preparar primero una operación válida y variar solo el actor. Guardar la semilla o secuencia que produjo un fallo aleatorio para incorporarlo a regresión.

## Verificar la trazabilidad y la cobertura

Las dos matrices conservan los 80 identificadores de invariantes y los 442 de casos límite de las ocho fichas. Para verificar que cada ID aparece una sola vez y que las pruebas citadas existen, ejecuta `python script/verify/traceability.py`. Las filas especifican qué se ejercitó por la interfaz, qué requirió un preestado preparado y qué capacidad excluye el mercado. [Verificador de referencias](../script/verify/traceability.py)

Para medir cobertura sin mezclar la instrumentación con los presupuestos de gas, ejecuta:

```sh
forge coverage --exclude-tests --no-match-path "test/performance/*" --no-match-coverage "^(script|test)/" --fuzz-seed 0x7665797261
```

Con este perfil se ejercitaron 893 de 902 líneas y 138 de 152 ramas en `src/`. Los presupuestos de gas se verifican en la compilación optimizada ordinaria.

## Presupuestos de rendimiento

La [suite de rendimiento](../test/performance/MarketGas.t.sol) mide el gas de una llamada con almacenamiento frío después de preparar la instancia. Excluye el coste intrínseco de la transacción y los reembolsos de gas. Los recibos de Anvil guardan por separado el gas efectivamente usado por la transacción. La referencia usa Forge 1.8.3, Solidity 0.8.35, EVM Cancun y optimizador con 200 ejecuciones.

| Préstamos activos | Préstamos cerrados | Consultar patrimonio | Aportar | Reembolsar |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 0 | 9.304 | 64.762 | 67.086 |
| 1 | 0 | 29.756 | 92.227 | 94.551 |
| 10 | 0 | 29.756 | 92.227 | 94.551 |
| 10 | 100 | 29.756 | 92.227 | 94.551 |
| 99 | 0 | 29.756 | 92.227 | 94.551 |
| 100 | 0 | 29.756 | 92.227 | 94.551 |
| 999 | 0 | 29.756 | 92.227 | 94.551 |
| 1 000 | 0 | 29.756 | 92.227 | 94.551 |

Con valoración completa se exige un máximo de 40.000 de gas para consultar el patrimonio y 110.000 para aportar o reembolsar. En [v0.2.0](https://github.com/Roger08G/veyra-exchange/blob/49fddd05a4a95285599ca6460aea2ef6eeba9b0a/docs/tests.md) las tres mediciones con 100 préstamos eran 1.833.737, 1.891.777 y 1.894.102. La preparación de la ventana se contabiliza aparte. El código desplegado ocupa 23.795 bytes para `Veyra`, 24.400 para `ConfiguredVeyra`, 3.164 para `RiskEngine` y 1.863 para `ChainlinkOracle`. La custodia externa tiene un margen de 176 bytes. El límite es de 24.576 por contrato.

| Operación | Gas medido | Presupuesto |
| --- | ---: | ---: |
| Depósito | 67.799 | 80.000 |
| Retirada | 76.476 | 90.000 |
| Pago | 74.448 | 90.000 |
| Apertura con un préstamo activo | 441.835 | 590.000 |
| Apertura con tasa máxima y 99 activos | 433.444 | 590.000 |
| Apertura con tasa máxima y 999 activos | 433.444 | 590.000 |
| Devolución parcial | 179.590 | 250.000 |
| Devolución total | 218.101 | 270.000 |
| Liquidación tras cambiar el precio | 207.793 | 280.000 |
| Consultar riesgo con 1 000 posiciones | 29.845 | 40.000 |
| Preparar 64 posiciones del siguiente minuto | 2.171.627 | 4.000.000 |
| Preparar 64 posiciones con deterioro | 2.339.143 | 4.000.000 |

En el [perfil externo de 18 decimales](../test/performance/ExternalGas.t.sol), la sincronización de 64 posiciones deterioradas utilizó 2.863.915 de gas con un límite de 4.000.000. Actualizar el precio de dos fuentes locales consumió 69.653 con un límite de 130.000. El coste real del adaptador también depende de los feeds elegidos.

En el [ensayo de riesgo externo](../test/performance/RiskGas.t.sol) con ambas ventanas preparadas, la vista previa consumió 81.262 de gas sobre un presupuesto de 180.000, la liquidación parcial acotada 532.310 sobre 900.000 y el refuerzo de garantía 337.752 sobre 600.000.

Las escrituras de préstamo actualizan los agregados y las ventanas válidas. Este coste adicional se aprecia en aperturas pequeñas y devoluciones. Los presupuestos de la tabla corresponden a los preestados medidos. Preparar dos ventanas o completar automáticamente la novena posición puede exigir más gas que una apertura con una sola ventana lista.

**Medición en Anvil.** El [escenario de capacidad](../script/verify/capacity.py) abre 1 000 préstamos de 10 MockUSD en 40 bloques con titulares distintos y rechaza el intento 1 001. Al cabo de un año comprueba la suma exacta de las deudas y el cambio de minuto. Una devolución con precio caducado y crédito pausado libera la plaza que ocupa el ID 1 001 al reanudar. Se procesa una salida en cola tras incorporar liquidez. El ensayo cambia el precio, observa la valoración pendiente y usa el sincronizador y el monitor de la instancia privada para comprobar el deterioro de las 1 000 posiciones.

| Transacción observada en Anvil | Gas del recibo |
| --- | ---: |
| Aportar | 84.627 |
| Reembolsar | 108.851 |
| Ocupar la última plaza liberada | 409.265 |
| Solicitar reembolso | 162.977 |
| Procesar el primer turno | 96.454 |

**Coste de mantenimiento.** En el primer minuto preparado tras el salto anual, 16 lotes sumaron 31.885.303 de gas. El más caro consumió 2.168.754. El siguiente minuto se preparó por adelantado con 31.772.671. El ensayo exige menos de 35 millones para cada barrido de referencia y hasta 4 millones por lote. El límite por bloque local es de 30 millones. El trabajo requiere varios bloques y crece con las posiciones activas. La reducción del coste de consulta no implica una reducción equivalente del coste total con poca actividad. [Reglas de valoración](./chains/ec-04-aportacion-y-retirada.md) · [Pruebas de capacidad](../test/regression/MarketCapacity.t.sol)
