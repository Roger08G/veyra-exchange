# Despliegue local

El mercado de simulación se despliega en Anvil con identificador de cadena 31337. El [script de Foundry](../script/deploy/Deploy.s.sol) crea MockUSD, MockETH y la custodia, asigna la emisión de los mocks al emisor de prueba y usa la cuenta del oráculo para publicar el precio inicial de 2 000 MockUSD por MockETH. Las cuentas de administración, oráculo, guardián, emisión y tesorería son distintas. Los tokens empiezan con suministro cero. [Configuración económica](./economic.md)

## Reproducir la aceptación completa

Desde la raíz del repositorio, con Foundry v1.8.3 (Forge, Cast y Anvil en el PATH), Python 3.10 o superior y el submódulo `lib/forge-std` disponible, ejecutar:

```sh
python script/verify/acceptance.py
```

El [ejecutor de aceptación](../script/verify/acceptance.py) arranca cuatro instancias independientes en puertos locales libres, utiliza el mismo script de despliegue en cada una y las cierra al terminar. Repite el [escenario principal y la liquidación con sobrante](./tests.md) dos veces cada uno. Usa la biblioteca estándar de Python y las cuentas desbloqueadas del nodo. Forge compila con la versión de Solidity y el perfil EVM de [foundry.toml](../foundry.toml).

- Verifica en cadena direcciones, roles, configuración de planes y mercado, decimales, activos habilitados, primer precio y estado inicial. El emisor de los mocks emite los tokens de prueba en las carteras de los actores. Cada titular autoriza y deposita desde la suya.
- Desactiva la minería automática después del despliegue. Coloca las operaciones simultáneas en una cola FIFO, mina el bloque y verifica el tiempo y el índice de cada recibo. Para observar el patrimonio justo antes de la liquidación con pérdida, toma una instantánea temporal, ejecuta la devolución y el cambio de precio, lee el patrimonio, recupera la instantánea y confirma el bloque completo con la liquidación.
- Compara los resultados con los importes esperados en unidades mínimas y con la repetición del mismo escenario. El proceso devuelve un código de error ante una desviación.

Los informes locales se guardan en `cache/acceptance/principal-{1,2}.json` y `cache/acceptance/sobrante-{1,2}.json`. Cada uno contiene el commit, versiones, direcciones, huellas del bytecode, comprobaciones y recibos completos. En un checkout, `dirtyWorkingTree` indica si había cambios pendientes. En el ZIP de la release, el informe lee el commit de `SOURCE_VERSION.json` y asigna `null` a `dirtyWorkingTree`. El campo `passed` indica si terminó correctamente.

Para comprobar la reserva, la cola y la recapitalización, ejecuta `python script/verify/solvency.py`. Los recibos y comprobaciones se guardan en `cache/solvency/report.json`.

Para reproducir el mercado de 1 000 posiciones, ejecuta `python script/verify/capacity.py`. Usa cuentas efímeras adicionales. El escenario compara la valoración con la suma por préstamo, mide lotes y operaciones, prueba un cambio de minuto, fuerza un nuevo precio y verifica el monitor y el sincronizador. El informe queda en `cache/capacity/report.json`.

## Instancia persistente

Para desplegar, detener, reanudar, copiar o restaurar una instancia privada, sigue el [manual de operación](./operacion.md). El [manual de incidentes](./incidentes.md) describe la conciliación y las condiciones para volver a abrir crédito.

## Entrega continua en Anvil

El [despliegue de activos externos](./mercados.md) acepta un perfil de mercado sobre contratos existentes en Anvil. El ensayo `python script/verify/external_market.py` genera `cache/external/report.json`.

Cada custodia crea un [motor de riesgo](./riesgo.md) propio en la transacción de despliegue. Su dirección forma parte del manifiesto. El ensayo `python script/verify/risk.py` guarda la evidencia en `cache/risk/report.json`.

El [workflow de GitHub Actions](../.github/workflows/test.yml) utiliza permisos globales vacíos y concede lectura de contenido por trabajo. Las acciones se fijan por revisión, Foundry por versión y forge-std por el commit del submódulo. El checkout descarta las credenciales y las cuentas que firman las transacciones son las de Anvil local.

| Ejecución | Validación | Evidencia |
| --- | --- | --- |
| Pull request, push a `main` o ejecución manual | Comprueba formato, compilación, tamaños, descubrimiento de las ocho suites, ABI y trazabilidad económica. Ejecuta Forge con semilla fija y mide el gas. | Inventario, mediciones de gas y `cache/scaling.json` con la variación por tamaño del mercado. |
| Tras superar la validación en `main` o en una ejecución manual | Ejecuta aceptación, solvencia, mercado externo, riesgo, capacidad y restauración con deuda viva sobre instancias aisladas en Anvil. | Cuatro informes de aceptación, uno de solvencia, uno de mercado externo, uno de riesgo, uno de capacidad y uno de recuperación con conciliación y estados del monitor. Si falla un paso, se conservan los informes alcanzados. |

La release de simulación se publica sobre el commit que superó ambos trabajos. Desde un checkout con el submódulo inicializado, `python script/release/package.py v0.5.0` empaqueta las revisiones del tag y de forge-std en `cache/release/`. El archivo `.sha256` permite verificar el ZIP antes de extraerlo. Usa `sha256sum -c veyra-v0.5.0.zip.sha256` en Linux o compara `Get-FileHash veyra-v0.5.0.zip -Algorithm SHA256` con la huella publicada en PowerShell. [Convenciones de GitHub](../AGENTS/github.md)
