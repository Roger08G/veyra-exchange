
# Cadenas económicas

En v0.5.0 cada mercado en Anvil tiene ocho cadenas económicas y una custodia común. Las fichas y ejemplos numéricos describen el mercado de referencia MockUSD/MockETH. La misma dirección de custodia recibe las autorizaciones ERC-20, mantiene las reservas y ejecuta las salidas. En [mercados externos](./mercados.md), sustituye MockUSD por el activo de deuda y MockETH por la garantía, con las precisiones, límites, tasas, reserva y antigüedad del perfil. El precio se expresa por una unidad entera de garantía. La suscripción cuesta diez unidades enteras de deuda. Las fichas asignan responsabilidades funcionales. Una operación que afecta a varias cadenas actualiza todas sus partidas en una transacción.

**Configuración de referencia en Anvil.** Las tarifas y los límites siguientes son elecciones de simulación. Se fijan al desplegar cada instancia. El oráculo publica el precio simulado. La instancia privada admite un préstamo activo por cuenta y hasta 1 000 entre todas las cuentas. El guardián o el administrador pueden pausar aperturas. Solo el administrador las reanuda. Un punto básico (pb) equivale a 1/10 000.

| Parámetro | Básico | De pago |
| --- | ---: | ---: |
| Cuota por periodo de 30 días | 0 | 10 MockUSD |
| Comisión sobre el bruto de una retirada | 10 pb | 5 pb |
| Comisión sobre el bruto de un pago | 20 pb | 5 pb |
| Comisión sobre el principal al abrir | 100 pb | 50 pb |
| Interés simple anual por utilización | 800–1 400 pb | 800–1 400 pb |

Cada comisión se redondea hacia abajo en unidades mínimas del activo. El plan básico es el predeterminado. El de pago rige desde el inicio incluido hasta la caducidad excluida. La tasa y la comisión de apertura del préstamo se fijan al abrirlo. El año de interés tiene 365 días y el tiempo se mide en segundos.

| Parámetro de mercado | Valor de referencia |
| --- | --- |
| Máximo al abrir | Deuda inicial ≤ 60 % del valor de la garantía |
| Liquidación | Deuda actual > 75 % del valor de la garantía |
| Ejecución parcial | Mitad de D, redondeada hacia abajo, si D alcanza dos tokens y la posición resultante cumple el umbral tras la adjudicación. [Política exacta](./riesgo.md). |
| Prima del liquidador | 5 % sobre el repago, limitada a la garantía de la posición |
| Precio inicial y antigüedad máxima | 2 000 MockUSD por MockETH, válido hasta 3 600 segundos inclusive |
| Unidad del precio | Unidades mínimas de MockUSD por 1 MockETH entero |
| Mínimo de depósito por token | 0 en la comparación estricta de EC-01. Se acepta desde una unidad mínima. |
| Principal por préstamo y agregado | 100 000 y 1 000 000 MockUSD, respectivamente |
| Utilización tras el desembolso | Hasta 60 % al 8 % anual. Aumenta hasta el 14 % al alcanzar el máximo del 90 %. |
| Reserva de pérdidas | 20 % de cada comisión de apertura, redondeado hacia abajo |

**Precio del crédito.** Se usa el principal vivo después del desembolso dividido entre caja más principal antes de abrir. La [ficha de apertura](./chains/ec-05-prestamos-y-garantias.md) fija las unidades, los redondeos y la cotización con tasa máxima. El tope de utilización limita las aperturas. Una salida de proveedores puede elevarla después. La primera solicitud pendiente de reembolso o un deterioro bruto positivo suspenden el crédito nuevo.

**Economía de los planes.** Con 10 000 MockUSD de principal durante 365 días al 8 %, sin amortización y a igual utilización, ambos planes devengan 800 para el fondo. El básico cuesta 900 sumando 100 de apertura. Si se compra un solo periodo de pago al abrir, el coste es 860 sumando 50 y la cuota de 10. De esos cobros iniciales la tesorería recibe 80 o 50, respectivamente, y la reserva 20 o 10. El descuento se financia con menores cobros iniciales, sin reducir el rendimiento contractual del fondo. La cuota iguala el ahorro de apertura por sí sola con 2 000 de principal. Es un ejemplo de simulación. Ni el rendimiento ni la suficiencia de la reserva están garantizados.

**Valoración.** `riskSnapshot` proyecta la deuda por posición. La recuperación estimada es el menor entre esa deuda y el valor de la garantía dividido entre 1,05, redondeado hacia arriba en unidades mínimas. El deterioro bruto suma los déficits individuales. El [patrimonio de EC-04](./chains/ec-04-aportacion-y-retirada.md) es caja más deuda menos deterioro bruto más la parte cubierta por la reserva. Se requiere precio vigente para operar participaciones con préstamos activos.

**Contabilidad agregada.** `portfolioTotals` mantiene la suma del principal vivo y la suma de cada principal por su tasa anual en puntos básicos. El primer valor determina la exposición. El segundo expresa la velocidad de devengo antes del redondeo. La [valoración de EC-04](./chains/ec-04-aportacion-y-retirada.md) preserva el redondeo por préstamo preparando 60 valores por minuto. Se lee el que corresponde al segundo de ejecución. Cada llamada de mantenimiento incorpora hasta 64 posiciones. El coste total de preparar una ventana crece con el número de posiciones vivas.

Con hasta ocho préstamos se permite una lectura directa si falta la ventana. Con más, una valoración incompleta impide cotizar, abrir, aportar, solicitar, ejecutar o realizar un reembolso directo. Se puede completar sin permisos especiales. Los cambios de precio invalidan ambas ventanas. La cobertura, la caja y los ingresos se consultan en el momento de la operación. [Procedimiento del operador](./operacion.md)

**Conciliación por token.** El saldo ERC-20 de la custodia es la suma de los disponibles de usuarios, las garantías bloqueadas, la caja libre del fondo, la reserva de pérdidas en MockUSD, los ingresos retenidos y cualquier excedente directo sin atribuir. La caja solo existe en MockUSD y la garantía solo en MockETH. Deudas y participaciones representan derechos sobre activos, no tokens adicionales en custodia. El fondo soporta la pérdida sin cobertura. El dinero disponible de otras cuentas sigue respaldado.

Los depósitos y las retiradas de usuario o tesorería son las operaciones del protocolo que mueven tokens entre una cartera y la custodia. Los envíos directos también cambian el balance ERC-20, pero quedan como excedentes sin atribuir. Los pagos, las suscripciones, el fondo y los préstamos se liquidan con movimientos internos.

**Movimientos por operación.** La tabla recoge las partidas que cambian al mismo instante de bloque. El total disponible de cada token cambia por la suma de los movimientos en las cuentas individuales. Una consulta de saldo o de deuda carece de efectos contables.

| Operación | Cargo y abono | Comprobación al confirmar |
| --- | --- | --- |
| Depósito | De la cartera del titular al disponible del mismo titular y token. | La entrada física y el abono igualan el importe solicitado. |
| Retirada de usuario | Del disponible bruto a la cartera del titular por el neto y a ingresos por la comisión. | La custodia disminuye por el neto. |
| Pago individual | Del disponible bruto del emisor al disponible neto del destinatario y a ingresos por la comisión. | La custodia se conserva y el total disponible disminuye por la comisión. |
| Contratación o renovación | Del disponible de MockUSD del titular a ingresos por la cuota. | Se registra exactamente un periodo por cobro. |
| Aportación o reembolso | Entre el disponible de MockUSD del proveedor y la caja del fondo. | Las participaciones del proveedor y el suministro varían en la misma cantidad. |
| Apertura | La caja cede el bruto, que se reparte entre disponible del prestatario, reserva e ingresos. Su MockETH pasa de disponible a bloqueado. | Deuda inicial igual al bruto e interés inicial cero. El patrimonio del fondo se conserva. |
| Devolución | Del disponible de MockUSD del prestatario a caja por el importe aplicado. | Baja primero el interés y después el principal. El pago total acredita toda la garantía y cierra. |
| Ajustar garantía | Entre disponible del titular y bloqueo del préstamo. | La reducción conserva el LTV de apertura sobre la deuda actual. Se recalcula deterioro sin mover caja. |
| Liquidar parcialmente | El liquidador aporta el pago a caja y recibe la parte adjudicada del bloqueo. | La deuda y la garantía restantes siguen en el mismo ID. El fondo no realiza pérdida. |
| Liquidar totalmente | El liquidador aporta el repago a caja y recibe su adjudicación. El titular recupera el sobrante. | Se da de baja la deuda pendiente tras el pago y se cubre primero con reserva. |
| Solicitar o cancelar reembolso | Solo cambia la cola de participaciones. | Se procesa en orden, al valor de ejecución y a favor del titular. |
| Dotar reserva | Del disponible propio a la reserva. | No se emiten participaciones ni se reconoce ingreso. |
| Recapitalizar | Del disponible propio a caja. | Disminuye la pérdida realizada pendiente sin alterar el suministro. |
| Retirada de tesorería | De ingresos retenidos a la cartera fija de tesorería por el importe íntegro del token. | El saldo físico y el retenido disminuyen en igual importe. |

**Consultas para integrar y verificar el mercado.** Deben poder leerse las direcciones de los dos activos y si cada uno está habilitado, los parámetros, el precio y su fecha, los saldos individuales y totales por token, las garantías bloqueadas, el plan efectivo y su caducidad. El fondo expone caja, patrimonio al tiempo del bloque, suministro y participaciones del titular. Un préstamo se identifica por un ID propio y permite consultar titular, estado, principal, interés exigible, deuda total, condiciones de apertura y garantía. La tesorería expone los ingresos retenidos por token. Los importes transferidos y los cambios de estado se reconstruyen a partir de los eventos de las operaciones confirmadas.

**Convención numérica.** Las cantidades de tokens, las participaciones, los precios y los saldos finales se expresan como enteros sin signo de hasta 256 bits. En las fórmulas, los productos, comparaciones y divisiones representan aritmética exacta hasta el redondeo explícito. Un producto temporal ancho puede dar un resultado final representable. La entrada fuera de dominio o el resultado económico final fuera de rango revierte la operación. Las variaciones con signo de las fichas expresan diferencias entre estados.

## `EC-01` Depósitos y Retiradas

[Ficha de EC-01](./chains/ec-01-depositos-y-retiradas.md) · Entrada de tokens, saldo disponible y retirada de fondos.

## `EC-02` Pagos y Transferencias

[Ficha de EC-02](./chains/ec-02-pagos-y-transferencias.md) · Pagos individuales en MockUSD y comisiones.

## `EC-03` Planes y Suscripciones

[Ficha de EC-03](./chains/ec-03-planes-y-suscripciones.md) · Vigencia, contratación, caducidad y renovación manual.

## `EC-04` Aportación y Retirada de Liquidez

[Ficha de EC-04](./chains/ec-04-aportacion-y-retirada.md) · Capital para préstamos, participaciones, rendimiento y reembolso.

## `EC-05` Préstamos y Garantías

[Ficha de EC-05](./chains/ec-05-prestamos-y-garantias.md) · Apertura, desembolso y bloqueo de garantías.

## `EC-06` Intereses y Devolución

[Ficha de EC-06](./chains/ec-06-intereses-y-devolución.md) · Interés simple y devoluciones parciales o completas.

## `EC-07` Liquidaciones y Pérdidas

[Ficha de EC-07](./chains/ec-07-liquidaciones-y-perdidas.md) · Liquidación de posiciones y asignación de pérdidas.

## `EC-08` Ingresos del Protocolo

[Ficha de EC-08](./chains/ec-08-ingresos-del-protocolo.md) · Registro y retirada de comisiones y cuotas cobradas.
