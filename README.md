<p align="center">
    <img src="./images/logo.png" alt="Logo de Veyra" width="190">
</p>

<h1 align="center">🪙 Veyra Exchange</h1>

<p align="center">
    💰 Veyra es una plataforma financiera que integra cuentas, pagos y préstamos con garantía 💰
</p>

Veyra es una plataforma financiera basada en contratos inteligentes EVM que integra cuentas, pagos y préstamos con garantía. Gestiona los fondos, las deudas, las comisiones y las pérdidas mediante reglas económicas explícitas.

## Alcance del MVP — `v0.1.0`

- **Entorno:** despliegue local en Anvil, con precios simulados y configurables para valorar las garantías.
- **Activos:** MockUSD (6 decimales) para pagos, cuotas, liquidez y deuda. MockETH (18 decimales) sirve de garantía. Las cuentas admiten depósitos y retiradas de ambos.
- **Mercado:** un único mercado de préstamos y un único fondo de liquidez.
- **Cuentas:** depósitos y retiradas, manteniendo los saldos disponibles para pagos separados del capital aportado al fondo de liquidez.
- **Pagos:** transferencias individuales entre cuentas, con comisiones según el plan vigente del emisor y registro de cada operación.
- **Planes:** un plan básico y uno de pago con duración fija, caducidad y renovación manual.
- **Liquidez:** aportaciones al fondo a cambio de participaciones y retiradas según el valor de estas y la liquidez disponible.
- **Préstamos:** un máximo de un préstamo activo por cuenta, respaldado por una garantía bloqueada y limitado por su valor. La tasa de interés y la comisión de apertura quedarán fijadas al abrirlo, según el plan vigente.
- **Intereses y devolución:** interés simple sobre el principal pendiente, devoluciones parciales o totales y liberación de la garantía restante al saldar la deuda.
- **Liquidaciones y pérdidas:** liquidación de posiciones que incumplan el umbral de garantía. La deuda incobrable reducirá el patrimonio del fondo y el valor de sus participaciones.
- **Ingresos del protocolo:** contabilización y retirada de comisiones y cuotas ya cobradas, separadas de los saldos de las cuentas y del patrimonio del fondo.

## Instancia privada de simulación

Sobre el MVP, el mercado persistente de Anvil admite hasta 100 préstamos activos. El oráculo publica el precio, el guardián o el administrador pueden detener nuevas aperturas y la tesorería retira sus ingresos. El monitor compara reservas, deudas y garantías en el mismo bloque. El ensayo operativo restaura una copia con una posición abierta y comprueba que puede saldarse.

## Economía

La aceptación local recorre un pago, una suscripción, dos aportaciones, un préstamo devuelto, otro liquidado con pérdida y los reembolsos y retiradas hasta vaciar la custodia. Una segunda instancia comprueba la devolución del sobrante de garantía al prestatario.

> [Cadenas económicas y configuración de referencia](./docs/economic.md) · [Tokens](./docs/tokens.md)

## Arquitectura

La [arquitectura de integración del MVP](./docs/arquitectura.md) define la custodia común, las interfaces, el estado que gestiona cada módulo y el orden de implementación.

## Despliegue

Necesitas Forge, Cast y Anvil 1.8.3 en el PATH y Python 3.10 o superior. Descarga `veyra-v0.1.0.zip` de la release. Incluye `lib/forge-std` en la revisión que fija el proyecto. También puedes obtener la misma revisión con Git. [Release v0.1.0](https://github.com/Roger08G/veyra-exchange/releases/tag/v0.1.0)

```sh
git clone https://github.com/Roger08G/veyra-exchange.git veyra
cd veyra
git switch --detach refs/tags/v0.1.0
git submodule update --init --recursive
```

Desde la raíz de Veyra, ejecuta la aceptación para probar el mercado completo:

```sh
python script/verify/acceptance.py
```

La aceptación despliega el mercado y los dos tokens en cuatro instancias efímeras y guarda los informes en `cache/acceptance/`. Para operar en una instancia persistente, crea un directorio de datos nuevo y arranca el supervisor:

```sh
python script/ops/instance.py init --home ../veyra-local
python script/ops/instance.py start --home ../veyra-local --port 8545
```

El RPC escucha en `127.0.0.1`. Desde otra terminal, consulta el estado con `python script/ops/monitor.py --home ../veyra-local`. El manifiesto `instance.json` registra las direcciones y cuentas de prueba.

> [Despliegue y aceptación](./docs/deploy.md) · [Instancia persistente y recuperación](./docs/operacion.md) · [Monitor e incidentes](./docs/incidentes.md)

## Tests y Validación

> [Plan de pruebas y escenario de aceptación](./docs/tests.md) · [Trazabilidad de cuentas, pagos, planes e ingresos](./docs/validacion/cuentas.md) · [Trazabilidad de fondo, crédito y liquidación](./docs/validacion/credito.md)

## Seguridad

> [Custodia, permisos y supuestos de seguridad](./docs/security.md)

## Licencia

[LICENSE](./LICENSE)
