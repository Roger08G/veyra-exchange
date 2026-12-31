# Monitor e incidentes de la instancia privada

La alerta `near_liquidation` señala salud entre 10 000 y 10 999. El titular puede reforzar su garantía o amortizar. Una posición en `liquidatableIds` cumple la condición económica, pero `liquidations_paused` impide ejecutarla. Ante un dato sospechoso, el guardián o el administrador puede activar `setLiquidationsPaused(true)`. Solo el administrador puede desactivarla. La pausa de aperturas por sí sola mantiene la liquidación disponible. [Riesgo, límites y escenarios de estrés](./riesgo.md)

En [mercados externos](./mercados.md), usa el directorio del manifiesto correspondiente. `oracle_refresh_required` pide sincronizar con el adaptador. `oracle_read_failed` exige revisar las fuentes antes de operar. Ante una caída del feed se permiten las devoluciones. El procedimiento de publicación manual solo corresponde al mercado de referencia.

Con la instancia en marcha y los artefactos de Forge de este despliegue, ejecuta desde la raíz:

```powershell
python script/ops/monitor.py --home ../veyra-050 --port 8545
```

Una lectura imprime JSON. El código de salida es 0 para estado normal, 1 para aviso y 2 para un fallo crítico, incluido un RPC inaccesible. Para seguimiento continuo, añade `--watch 15`. El monitor vuelve a intentar la lectura en cada intervalo. La salida estándar puede redirigirse a un registro local. [Monitor](../script/ops/monitor.py)

El monitor identifica la cadena por el bloque de despliegue, las cuentas, los recibos y las huellas del bytecode. Usa el mismo bloque para leer todas las partidas y verifica su hash al final. Reconstruye principal, peso anual, deuda, garantía y deterioro con páginas de hasta 64 posiciones en el mismo bloque. Cuando la ventana no está lista y hay más de ocho activos, devuelve `equity: null` y la suma independiente en `portfolio.reconstructedEquity`. Esta suma sirve para diagnóstico. No habilita operaciones. Con precio válido muestra las posiciones que superan estrictamente el umbral de liquidación. Con precio caducado o ausente devuelve `liquidatableIds: null`. Los importes del informe están en unidades mínimas.

| Señal | Actuación |
| --- | --- |
| RPC inaccesible o identidad inesperada | Comprueba el puerto, el proceso y el manifiesto de esa instancia antes de firmar. Compara la huella del bloque de creación, especialmente si hay dos copias restauradas. |
| Déficit de custodia o discrepancia de posiciones | Pausa nuevas aperturas. Guarda bloque, JSON y recibos y toma una copia. Cuadra MockUSD contra disponibles, caja, reserva e ingresos retenidos, y MockETH contra disponibles, garantía e ingresos retenidos. Compara el patrimonio con caja más deuda proyectada menos deterioro sin cobertura. Reproduce el incidente en una restauración aislada. |
| Excedente sin atribuir | Identifica la transferencia externa mediante recibos. El exceso permanece separado. Distribuirlo como ingreso o como rendimiento alteraría las obligaciones reconocidas. |
| Precio próximo a caducar, ausente o caducado | El oráculo comprueba unidades y publica el precio de la simulación. Se avisa a partir de 3 240 segundos de edad. A los 3 600 aún es válido. Con más de 3 600 segundos fallan aperturas, liquidaciones y operaciones sobre participaciones con préstamos activos. Se puede cancelar turno y devolver deuda. Los tiempos corresponden al bloque observado. Si la cadena está inactiva y el precio caducaría al minar, el monitor avisa por separado a partir del timestamp del bloque pendiente. La elegibilidad de las posiciones se calcula en el último bloque confirmado. |
| Posición liquidable | Confirma precio y deuda del bloque, saldo MockUSD del liquidador y diferencia con el umbral. La transacción vuelve a calcular los tres importes al ejecutarse. Comprueba en el recibo el repago, la baja y la garantía adjudicada o devuelta. La alerta no envía transacciones. |
| `portfolio_sync_required` o `next_portfolio_pending` | Comprueba `portfolio.current` y `portfolio.next`. Ejecuta el [sincronizador](./operacion.md) y confirma que el contador procesado alcanza el total. La segunda alerta avisa al pasar la mitad del minuto si el siguiente sigue incompleto. |
| `invalid_portfolio_progress`, `portfolio_totals_mismatch` o `position_totals_mismatch` | Pausa aperturas, conserva bloque, JSON y checkpoint. Compara los IDs paginados, los recibos de aperturas y cierres y el precio con el estado restaurado. Una discrepancia contable requiere investigación independiente del progreso de carga. |
| `impaired_portfolio` | Confirma el precio. Compara `impairment` y `covered` con las recuperaciones de EC-07 y la reserva. Se suspenden las aperturas aunque la reserva cubra el deterioro. |
| `redemptions_pending` | Lee `redemptionQueue` y comprueba la caja para el primer turno. Cualquier cuenta puede procesarlo. Si falta caja hay que esperar una entrada o que el titular cancele. |
| `unreplenished_loss` | Concilia `LossSettled` y el contador `uncoveredLoss`. Solo una cuenta que acepte aportar su propio saldo puede recapitalizar hasta el déficit pendiente, sin recibir participaciones. |
| Caja agotada, capacidad o pausa | Coteja caja, patrimonio y pasivos. A partir de 900 préstamos se avisa. Al llegar a 1 000 solo un cierre libera una plaza. La falta de caja puede impedir un reembolso aunque el patrimonio sea positivo. |

## Pausar y reanudar

El guardián o el administrador llama a `pauseOpenings()` en Veyra. Conserva el hash de transacción y confirma `openingsPaused()` en el bloque del recibo. Se mantienen los pagos, las retiradas cubiertas, las devoluciones y las liquidaciones con precio vigente. El modo de emergencia limita el crecimiento del crédito. La deshabilitación de activos exige ausencia de obligaciones y no sirve para pausar el mercado con deuda viva.

Tras resolver el incidente, verifica identidad, precio y conciliación en origen y en la copia de ensayo. Reanuda con `resumeOpenings()` desde la cuenta administradora y comprueba el recibo. Las cuentas de Anvil están desbloqueadas. Cualquier proceso con acceso al RPC local puede utilizarlas. La separación de roles sirve para ensayar permisos en este entorno de confianza.

## Recuperar el servicio

Sigue el procedimiento de copia y restauración en un directorio nuevo. Registra el hash independiente de la copia, bloque, tiempo y última transacción confirmada. Compara estos datos con los del operador antes de aceptar nuevas escrituras para evitar que dos copias del mismo mercado diverjan. Tras un cierre inesperado, las operaciones posteriores al último checkpoint íntegro pueden requerir conciliación. Mantén la copia original hasta verificar el ensayo con deuda viva. [Operación y ensayo de recuperación](./operacion.md)
