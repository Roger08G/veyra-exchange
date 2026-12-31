<p align="center">
    <img src="./images/logo.png" alt="Logo de Veyra" width="190">
</p>

<h1 align="center">🪙 Veyra Exchange</h1>

<p align="center">
    💰 Veyra es una plataforma financiera que integra cuentas, pagos y préstamos con garantía 💰
</p>

Veyra es una plataforma financiera basada en contratos inteligentes EVM que integra cuentas, pagos y préstamos con garantía. Gestiona los fondos, las deudas, las comisiones y las pérdidas mediante reglas económicas explícitas.

## Alcance del protocolo — `v0.5.0`

**Gestión de riesgo y liquidaciones.** El prestatario puede reforzar la garantía o retirar el exceso manteniendo el LTV de apertura. Cada mercado calcula la salud, el precio mínimo seguro y el resultado de una liquidación. Si cobrar la mitad de la deuda devuelve la posición al umbral y cumple los mínimos, la ejecución es parcial. En otro caso se cierra con la reserva como primera cobertura de pérdida. [Reglas y operación](./docs/riesgo.md)

Ejecuta `python script/verify/risk.py` para reproducir una caída de precio, un rescate, una liquidación parcial y una pérdida posterior en Anvil. El informe queda en `cache/risk/report.json`.

**Activos externos, oráculos y configuración de mercados.** Cada despliegue configura una pareja de ERC-20 de 6 a 18 decimales, un fondo aislado y sus parámetros de riesgo. El precio puede venir de una fuente directa o de dos fuentes con una moneda común. Los límites quedan fijados al desplegar. [Guía de configuración y operación](./docs/mercados.md)

Para probar el mercado externo con contratos locales independientes, ejecuta `python script/verify/external_market.py` desde la raíz. El informe queda en `cache/external/report.json`. La versión está destinada a simulaciones en Anvil con activos de prueba.

### Mercado de referencia

- **Entorno:** despliegue local en Anvil, con precios simulados y configurables para valorar las garantías.
- **Activos:** MockUSD (6 decimales) para pagos, cuotas, liquidez y deuda. MockETH (18 decimales) sirve de garantía. Las cuentas admiten depósitos y retiradas de ambos.
- **Mercado:** un único mercado de préstamos y un único fondo de liquidez.
- **Cuentas:** depósitos y retiradas, manteniendo los saldos disponibles para pagos separados del capital aportado al fondo de liquidez.
- **Pagos:** transferencias individuales entre cuentas, con comisiones según el plan vigente del emisor y registro de cada operación.
- **Planes:** un plan básico y uno de pago con duración fija, caducidad y renovación manual.
- **Liquidez:** aportaciones al fondo a cambio de participaciones y retiradas según el valor de estas y la liquidez disponible. Una cola por orden de solicitud permite esperar a que haya caja.
- **Préstamos:** un máximo de un préstamo activo por cuenta, respaldado por una garantía bloqueada y limitado por su valor. Al abrir se fija una tasa anual del 8 % al 14 % según la utilización y una comisión según el plan. El mercado permite hasta 100 000 MockUSD por préstamo y un millón de principal total.
- **Intereses y devolución:** interés simple sobre el principal pendiente, devoluciones parciales o totales y liberación de la garantía restante al saldar la deuda.
- **Liquidaciones y pérdidas:** liquidación de posiciones que incumplan el umbral de garantía. Se descuenta el deterioro antes del cierre. Una reserva recibe el 20 % de cada comisión de apertura y cubre las pérdidas antes que los proveedores. Se admiten dotaciones y recapitalizaciones voluntarias.
- **Ingresos del protocolo:** contabilización y retirada de comisiones y cuotas ya cobradas, separadas de los saldos de las cuentas y del patrimonio del fondo.

## Instancia privada de simulación

El mercado persistente de Anvil admite hasta **1 000 préstamos activos**. La contabilidad agrega el principal y su peso anual al modificar cada préstamo. Con la valoración preparada, consultar el patrimonio, aportar y reembolsar tienen coste constante. El oráculo publica el precio, el guardián o el administrador pueden pausar aperturas y liquidaciones por separado y la tesorería retira sus ingresos. El monitor compara reservas, deudas y garantías en el mismo bloque. El ensayo operativo restaura una copia con una posición abierta y comprueba que puede saldarse.

## Economía

La aceptación local recorre un pago, una suscripción, dos aportaciones, un préstamo devuelto, otro liquidado con pérdida y los reembolsos y retiradas hasta vaciar la custodia. Una segunda instancia comprueba la devolución del sobrante de garantía al prestatario. El [ensayo de solvencia](./script/verify/solvency.py) comprueba la cola, la reserva y la recapitalización.

> [Cadenas económicas y configuración de referencia](./docs/economic.md) · [Tokens](./docs/tokens.md)

## Arquitectura

La [arquitectura de integración de Veyra](./docs/arquitectura.md) define la custodia común, las interfaces, el estado que gestiona cada módulo y el orden de implementación.

## Despliegue

Necesitas Forge, Cast y Anvil 1.8.3 en el PATH y Python 3.10 o superior. Descarga `veyra-v0.5.0.zip` de la release. Incluye `lib/forge-std` en la revisión que fija el proyecto. También puedes obtener la misma revisión con Git. [Release v0.5.0](https://github.com/Roger08G/veyra-exchange/releases/tag/v0.5.0)

```sh
git clone https://github.com/Roger08G/veyra-exchange.git veyra
cd veyra
git switch --detach refs/tags/v0.5.0
git submodule update --init --recursive
```

Desde la raíz de Veyra, ejecuta la aceptación para probar el mercado completo:

```sh
python script/verify/acceptance.py
python script/verify/solvency.py
python script/verify/external_market.py
python script/verify/risk.py
```

La aceptación despliega el mercado y los dos tokens en cuatro instancias efímeras y guarda los informes en `cache/acceptance/`. El ensayo adicional genera `cache/solvency/report.json`. Para usar v0.5.0 crea una instancia nueva. Los checkpoints de v0.1.0, v0.2.0, v0.3.0 y v0.4.0 conservan los contratos anteriores y no se migran.

```sh
python script/ops/instance.py init --home ../veyra-050
python script/ops/instance.py start --home ../veyra-050 --port 8545
```

El RPC escucha en `127.0.0.1`. Desde otra terminal, consulta el estado con `python script/ops/monitor.py --home ../veyra-050`. El manifiesto `instance.json` registra las direcciones y cuentas de prueba.

**Con más de ocho préstamos**, mantén este proceso en una terminal adicional. Prepara la valoración del minuto actual y del siguiente en lotes de hasta 64 posiciones. Usa la cuenta local de prueba `payer`. Cualquier cuenta puede ejecutar la sincronización.

```sh
python script/ops/sync_portfolio.py --home ../veyra-050 --port 8545 --watch 10
```

Al cambiar el precio hay que recalcular la valoración. Mientras esté incompleta, las aperturas y operaciones del fondo que dependen de ella esperan. Las devoluciones, la cancelación de turnos y las liquidaciones habilitadas con precio vigente siguen disponibles. Para reproducir la prueba aislada de 1 000 préstamos, ejecuta `python script/verify/capacity.py`.

> [Despliegue y aceptación](./docs/deploy.md) · [Instancia persistente y recuperación](./docs/operacion.md) · [Monitor e incidentes](./docs/incidentes.md)

## Tests y Validación

> [Plan de pruebas y escenario de aceptación](./docs/tests.md) · [Trazabilidad de cuentas, pagos, planes e ingresos](./docs/validacion/cuentas.md) · [Trazabilidad de fondo, crédito y liquidación](./docs/validacion/credito.md)

## Seguridad

> [Custodia, permisos y supuestos de seguridad](./docs/security.md)

## Licencia

[LICENSE](./LICENSE)
