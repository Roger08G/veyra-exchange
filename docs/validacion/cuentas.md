# Trazabilidad de cuentas, pagos, planes e ingresos

La matriz enlaza los 219 casos límite y las 34 invariantes de EC-01, EC-02, EC-03 y EC-08 con las aserciones del MVP. Un identificador se interpreta dentro de su sección. Las cantidades sin símbolo se expresan en unidades mínimas del activo correspondiente.

| Tipo | Alcance de la evidencia |
| --- | --- |
| Ejecución | Operación o secuencia sobre el contrato desplegado en la EVM de Forge y comparación con su resultado esperado. |
| Preparado | Se induce un límite, una respuesta de token, una situación de contabilidad inconsistente o una cancelación exterior. La columna de resultado delimita el punto observado. |
| Ausencia ABI | La lista completa de mutaciones del artefacto no ofrece la capacidad descrita. Los selectores de ejemplo confirman además la reversión y conservación de estado para esas llamadas. |
| Fuera de perfil | La configuración fija, las unidades o el modelo del mercado impiden alcanzar la condición. La prueba referencia la restricción o la rama aplicable. |

Las pruebas nuevas se ejecutan con `forge test --match-contract "^(CustodyCasesTest|PaymentPlanCasesTest|RevenueCasesTest)$"`. La matriz también cita pruebas de la suite completa, que se ejecuta con `forge test`. Para las filas de ausencia, ejecutar `forge build` y `python script/verify/market_abi.py`. El verificador compara todas las firmas mutables del contrato y comprueba la ausencia de entradas genéricas. [Verificador de la ABI](../../script/verify/market_abi.py)

La huella de estado usada al rechazar operaciones incluye el físico y las autorizaciones ERC-20 de los participantes, los disponibles, la habilitación, los retenidos, los planes, las posiciones, las participaciones, la caja y el patrimonio. El modelo de secuencias calcula sus propios saldos y registra los excedentes a partir de sus envíos. Los eventos de una operación exitosa se comparan por emisor, orden, campos indexados e importes cuando son el objeto de la prueba. [Comparación de estados](../../test/validation/AccountsCaseBase.sol) · [Modelo económico](../../test/support/EconomicHandler.sol) · [Aceptación con recibos en Anvil](../../script/verify/acceptance.py)

## EC-01

[Depósitos y retiradas](../chains/ec-01-depositos-y-retiradas.md)

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| INV-01 | Ejecución | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | El modelo concilia por token disponibles, garantía, caja, reserva, ingresos y excedente conocido contra el balance físico tras cada paso. |
| INV-02 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Se suman los disponibles individuales del mismo token y se comparan con el total expuesto. |
| INV-03 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances` | En igualdad se cargan cartera y autorización y se acredita el delta exacto. Una diferencia revierte el movimiento. |
| INV-04 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor`, `testFuzzWithdrawEntireBalance` | El bruto se descompone en neto pagado y comisión retenida. Se comparan físico del usuario y de la custodia. |
| INV-05 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Dos titulares operan con ambos tokens y solo cambian los saldos afectados. |
| INV-06 | Ejecución | `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | El respaldo bloqueado permanece intacto antes y después de depósitos, retiradas y rechazos. |
| INV-07 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testSurplusNeitherCreatesRevenueNorPreventsDisablingVacantAsset` | Las transferencias directas dejan excedente ajeno a los disponibles e ingresos, antes y después de depósitos válidos. |

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| CL-01 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Un ERC-20 con el mismo símbolo puede llegar físicamente por envío directo, pero depositarlo revierte y su disponible permanece en cero. |
| CL-02 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | El mínimo es cero. El importe cero revierte para ambos activos y las unidades positivas se acreditan y retiran. |
| CL-03 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testFalseTransferFromDoesNotCreditDeposit` | Comprueba por separado saldo, autorización y retorno falso del token. La autorización y los balances sobreviven al intento fallido. |
| CL-04 | Preparado | `testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances` | Se simula una lectura con incremento 0, 9 u 11 para una solicitud de 10. Los tres intentos revierten y restituyen la autorización. |
| CL-05 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `test_InitialStateAndRoundTripInBothAssets` | El primer depósito se atribuye al par titular-token correcto y el despliegue expone 6 y 18 decimales. |
| CL-06 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | Los disponibles y los ingresos empiezan en cero. Una entrada de dos unidades lleva el total a dos. |
| CL-07 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Dos depósitos de 3 y 7 del mismo titular y otro de 11 dejan los individuales en 10 y 11 y el total en 21. |
| CL-08 | Preparado | `testMaxDepositFitsThenOverflowInEitherBucketRollsBackTransfer` | Un total o un disponible individual previamente al máximo impide acreditar otra unidad tras la transferencia. Estado y allowance se restauran. |
| CL-09 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | Un bruto cero o una unidad por encima del disponible revierte. También se prueba el rechazo sin fondos. |
| CL-10 | Ejecución | `testFuzzWithdrawEntireBalance` | Al retirar todo, el disponible queda en cero y el usuario recibe el bruto menos la comisión exacta. |
| CL-11 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | Una unidad se entrega íntegra y el retenido sigue en cero. |
| CL-12 | Fuera de perfil | `testFuzzConfiguredFeeBoundsForBothPlans` | Una tarifa que cobre más que el bruto no pertenece a esta instancia. Las dos tarifas fijas dejan siempre un neto positivo. |
| CL-13 | Fuera de perfil | `testFuzzConfiguredFeeBoundsForBothPlans` | Una comisión igual al bruto positivo tampoco surge con 5 o 10 pb. El bruto cero se rechaza antes del cálculo. |
| CL-14 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor` | Al expirar el plan, 1.001 unidades generan una de comisión. El neto es exactamente 1.000. |
| CL-15 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor` | Los brutos enteros se redondean por separado en la secuencia 1.999, 1.001, 999 y 2.000. |
| CL-16 | Ejecución | `testFalseAndRevertingOutboundTransferKeepAllLedgerEntries` | Un retorno falso y una reversión explícita del token conservan el estado anterior de la salida. |
| CL-17 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor` | La retirada anterior al vencimiento usa 5 pb. En la fecha exacta de caducidad se aplican 10 pb. |
| CL-18 | Preparado | `testMaxDepositFitsThenOverflowInEitherBucketRollsBackTransfer`, `testFuzzWithdrawEntireBalance` | Se acepta el depósito hasta el máximo; el desbordamiento preparado revierte y la retirada fuzz se contrasta con bruto dividido por 1.000. |
| CL-19 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | El proveedor retira una parte y el prestatario todo su disponible ETH. Se mantienen el saldo ajeno y el bloqueo. |
| CL-20 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor` | Las cuatro retiradas generan un total de 3 unidades retenidas del mismo token. |
| CL-21 | Ejecución | `testFuzzWithdrawEntireBalance` | La diferencia entre el bruto y el neto coincide con el retenido y con la custodia residual. |
| CL-22 | Preparado | `testInexactTransferRollsBackGrossDebitAndCollectedFee`, `testTreasuryReceiptOneUnitShortRevertsAllAccounting` | Un retorno positivo sin salida física, o un neto recibido incorrecto bajo el mismo adaptador, revierte la transacción. |
| CL-23 | Ejecución | `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Con 1 ETH bloqueado y cero disponible, una retirada de una unidad revierte. Otras retiradas conservan la posición. |
| CL-24 | Preparado | `testPayoutMustLeaveOtherUsersBacked` | Una unidad de déficit físico hace fallar la salida, aunque el titular tenga saldo suficiente. El intento no consume reservas ajenas. |
| CL-25 | Ejecución | `testSurplusNeitherCreatesRevenueNorPreventsDisablingVacantAsset` | Una donación de 1 y un depósito posterior de 2 dejan 3 físicos, 2 disponibles y cero ingresos. |
| CL-26 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testAllowanceToCustodyDoesNotLetAnotherAccountDepositForOwner` | El administrador intenta retirar sobre su disponible vacío y falla, aunque terceros tengan saldo. La autorización ERC-20 se asocia solo al titular. |
| CL-27 | Preparado | `test_AllMutationsUseTheSameCustodyLock`, `testZeroThenExactAllowanceAndWalletForEachAsset` | Con el candado ocupado se rechaza la entrada. Dos retiradas normales de una unidad solo consumen las dos unidades acreditadas. |
| CL-28 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled`, `testSurplusNeitherCreatesRevenueNorPreventsDisablingVacantAsset` | Se rechaza la baja tanto por ingresos retenidos como por disponibles pendientes. Un excedente por sí solo permite la baja. |
| CL-29 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | Tras retirar 10 MockUSD de tesorería quedan respaldados los 100 MockUSD del usuario. |
| CL-30 | Preparado | `testPayoutMustLeaveOtherUsersBacked`, `testZeroThenExactAllowanceAndWalletForEachAsset` | Una unidad de déficit revierte. En respaldo exacto, el usuario puede retirar la unidad que posee. |
| CL-31 | Ejecución | `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Depositar y retirar disponibles de dos usuarios conserva los datos y la cantidad de la garantía activa. |
| CL-32 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | La segunda donación se hace tras generar comisión y disponible. El total final excluye ambas donaciones. |
| CL-33 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Casos por ambos tokens y varios usuarios más conciliación contra el modelo en cada paso de la campaña de secuencias. |
| CL-34 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | Físicos, disponibles e ingresos vacíos para ambos tokens y retirada positiva rechazada. |
| CL-35 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Tras pagar la cuota exacta, la custodia de 10 es íntegramente ingreso. Una retirada del usuario por una unidad falla. |
| CL-36 | Preparado | `testPreparedRetainedDisagreesWithRecordedOriginAndCannotCreateBacking` | Un retenido preparado superior al físico en una unidad queda identificado y la salida no crea respaldo. |
| CL-37 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Se verifican primero una unidad y después tres unidades de excedente acumulado independientes de los abonos. |
| CL-38 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testFuzzWithdrawEntireBalance` | El respaldo es exacto. La salida sin comisión deja cero físico; cuando se cobra, queda exactamente la comisión en custodia. |
| CL-39 | Preparado | `testInconsistentTotalAboveAndBelowIsObservableAndUnderflowRollsBack` | Se prepara el total una unidad por encima o por debajo del único disponible y se muestra la divergencia aun tras un intento rechazado. |
| CL-40 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testSplitWithdrawalsAndExpiryUseEachOperationsFloor` | El último saldo se retira íntegro. Los totales se consultan por token y no se mezcla la comisión de la suscripción en USD con la de ETH. |
| CL-41 | Preparado | `testMaxDepositFitsThenOverflowInEitherBucketRollsBackTransfer` | Máximo menos uno más un depósito de una unidad cabe. El desbordamiento del saldo o del total se induce y revierte. |
| CL-42 | Preparado | `testInconsistentTotalAboveAndBelowIsObservableAndUnderflowRollsBack` | El total preparado vale cero para un titular con una unidad. La retirada provoca pánico aritmético y devuelve el estado previo. |
| CL-43 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | El último depósito aumenta 11 aunque ya existan reservas, donaciones e ingreso. El retenido continúa en 1. |
| CL-44 | Preparado | `testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances` | Cero, una unidad menos y una unidad más de delta observado provocan la misma reversión completa. |
| CL-45 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | La autorización y el saldo físico se prueban por separado en igualdad y con una unidad menos. Solo la igualdad de ambos acepta el depósito. |
| CL-46 | Preparado | `test_AllMutationsUseTheSameCustodyLock`, `testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances` | El candado ocupado rechaza depositar y el delta incorrecto impide acreditar una entrada común a dos movimientos. |
| CL-47 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset` | El titular retira una unidad mínima, recibe una y deja cero de comisión en ambos activos. |
| CL-48 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor`, `testZeroThenExactAllowanceAndWalletForEachAsset` | Retirar 1.001 da una unidad de comisión. En bruto uno, la comisión cero equivale a bruto menos uno. |
| CL-49 | Preparado | `testFalseAndRevertingOutboundTransferKeepAllLedgerEntries` | Retorno falso y reversión del ERC-20 después del débito restituyen cuenta, total, físico y retenido. |
| CL-50 | Preparado | `testRevenueOverflowDuringWithdrawalRevertsDebitBeforeExternalTransfer`, `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | La retirada con retenido máximo revierte al sumar la comisión. La rama de suma representable se comprueba en la misma contabilidad de ingresos mediante un pago. Un retenido máximo menos uno y el bruto necesario para cobrar otra unidad excederían el respaldo ERC-20 antes de una retirada ordinaria. |
| CL-51 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Dos titulares y ambos tokens conservan sus saldos individuales y totales. La garantía de la posición se consulta separadamente. |
| CL-52 | Preparado | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testFalseAndRevertingOutboundTransferKeepAllLedgerEntries` | Comparación de estado tras un rechazo de entrada y tras fallo de transferencia con un débito ya calculado. |
| CL-53 | Preparado | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `test_AllMutationsUseTheSameCustodyLock` | Las llamadas ordinarias cargan la cuenta del remitente. En el estado preparado de candado ocupado retroceden todas las entradas mutables. |
| CL-54 | Ejecución | `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | El titular con solo garantía no retira. Tras obtener tres unidades disponibles puede retirarlas y conserva toda la garantía. |
| CL-55 | Ejecución | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Una unidad por encima revierte. Los casos de una unidad por debajo y saldo exacto comprueban el neto y el saldo restante. |
| CL-56 | Ejecución | `testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits` | Un depósito y retiradas de dos usuarios mantienen sin cambios el préstamo y la garantía inicial. |
| CL-57 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Donaciones de 1 y 2 en cada activo, antes y después de operaciones reconocidas, suman tres unidades sin titular ni ingreso. |
| CL-58 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Un envío directo del ERC-20 homónimo lo deja fuera de la lista habilitada y de todos los disponibles. |
| CL-59 | Preparado | `testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances`, `test_AllMutationsUseTheSameCustodyLock` | Se prepara un delta observado de 11 al depositar 10 y se rechaza la atribución; el candado impide otra entrada contable. Se verifica el efecto ambiguo, sin ejecutar una devolución de llamada de un token externo. |
| CL-60 | Preparado | `testZeroThenExactAllowanceAndWalletForEachAsset`, `testMaxDepositFitsThenOverflowInEitherBucketRollsBackTransfer`, `testFalseAndRevertingOutboundTransferKeepAllLedgerEntries`, `testPayoutMustLeaveOtherUsersBacked` | Estado comparable antes y después de un rechazo por validación, transferencia, desbordamiento contable o comprobación de respaldo final. |

## EC-02

[Pagos y transferencias](../chains/ec-02-pagos-y-transferencias.md)

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| INV-01 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El cargo bruto equivale al neto más la comisión en estado y evento. La custodia física es constante. |
| INV-02 | Ejecución | `invariant_CustodyPositionsAndEquityMatchIndependentModel`, `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | La suma de los disponibles por token se compara después de cada paso con el total. Los cargos y abonos de los pagos se cotejan individualmente. |
| INV-03 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | Con una unidad menos de saldo el pago falla. La cuenta con participaciones pero sin disponible tampoco puede pagar. |
| INV-04 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | El prestatario ajeno conserva su disponible y su posición cuando se paga entre otros dos actores. |
| INV-05 | Ejecución | `testPaymentRoundingForSplitAmountsAndUint256Maximum`, `testPaymentUsesPaidRateJustBeforeExpiryAndBasicRateAtExpiry` | La tarifa depende del emisor en el instante de ejecución y su resultado entero se contrasta con una fórmula independiente. |
| INV-06 | Preparado | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition`, `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | Rechazo de validación, fallo preparado posterior al débito y cancelación exterior restauran las partidas previas. |
| INV-07 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | Los disponibles en ambos activos, las participaciones y la garantía se observan antes y después del pago. |
| INV-08 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | La ABI carece de función por lotes y de entrada genérica. Se ensayan solicitudes representativas sin movimientos. |

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| CL-01 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | Un emisor con el bruto disponible carga su propia cuenta y el destinatario recibe el neto. |
| CL-02 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | La ABI carece de pago por cuenta ajena. El selector de pago delegado revierte sin cambios. |
| CL-03 | Ejecución | `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | La dirección cero revierte como destinatario y permanece intacto el importe que después se paga válidamente. |
| CL-04 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | Un destinatario sin saldo previo recibe 99,80 MockUSD sobre un bruto de 100. |
| CL-05 | Ejecución | `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | El autopago se rechaza antes del débito. |
| CL-06 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | No hay argumento de activo en el pago individual. El selector con un token alternativo revierte. |
| CL-07 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | La variante que incluye MockETH se rechaza y no mueve ninguna partida. |
| CL-08 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Los disponibles ETH de emisor y destinatario quedan en 11 y 12. El pago solo cambia MockUSD. |
| CL-09 | Ejecución | `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | El pago cero revierte y una unidad posterior se acepta. |
| CL-10 | Ejecución | `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | Una unidad paga una unidad al destinatario con cero de comisión. |
| CL-11 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Después de dos instrucciones queda exactamente una unidad del saldo de 2.001. |
| CL-12 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El primer pago agota exactamente el saldo del emisor. |
| CL-13 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Con una unidad disponible, un bruto de dos revierte y después se puede pagar exactamente una. |
| CL-14 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | El proveedor con participaciones pero sin disponible no puede pagar una unidad. |
| CL-15 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El bruto exacto se puede pagar aunque se cobre comisión, sin exigir saldo adicional. |
| CL-16 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | Se comprueban un primer abono y dos abonos iguales al mismo destinatario. |
| CL-17 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El caso de una cuenta con saldo y el caso con otros usuarios conservan el total después de descontar la comisión. |
| CL-18 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Había comisión de apertura y excedente externo antes del pago. El físico permanece constante y el retenido aumenta solo por los dos nuevos cobros. |
| CL-19 | Preparado | `testPaymentRoundingForSplitAmountsAndUint256Maximum`, `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | Un pago de uint256 máximo calcula su comisión como bruto dividido por 500. Un disponible receptor ya al máximo revierte al acreditar. |
| CL-20 | Preparado | `testInconsistentTotalAboveAndBelowIsObservableAndUnderflowRollsBack`, `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | La discrepancia inducida es observable por cuenta y total. Un fallo contable posterior al débito no corrige ni oculta el estado preparado. |
| CL-21 | Ejecución | `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | Una unidad se acredita íntegra y el retenido queda a cero. |
| CL-22 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | La cadena cobra 0,20 sobre 100 MockUSD y abona los 99,80 restantes. |
| CL-23 | Ejecución | `testPaymentRoundingForSplitAmountsAndUint256Maximum` | Sobre 501 unidades se cobra exactamente una, con redondeo independiente del pago anterior. |
| CL-24 | Fuera de perfil | `testFuzzConfiguredFeeBoundsForBothPlans` | Un pago positivo con comisión igual al bruto requiere tarifas externas al perfil. Los dos porcentajes efectivos mantienen neto positivo. |
| CL-25 | Fuera de perfil | `testFuzzConfiguredFeeBoundsForBothPlans` | La comisión mayor que el bruto es inalcanzable con 5 o 20 pb y el cociente entero comprobado. |
| CL-26 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El bruto coincide con neto más comisión en el evento y en las cuentas. |
| CL-27 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | El pago por el saldo completo demuestra que la comisión sale del bruto y no se suma al cargo. |
| CL-28 | Ejecución | `testPaymentUsesPaidRateJustBeforeExpiryAndBasicRateAtExpiry` | Con el mismo importe, el pago anterior al vencimiento abona 99,95 y el del instante de vencimiento 99,80. |
| CL-29 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Dos pagos idénticos generan dos eventos y cuatro unidades adicionales retenidas en MockUSD. |
| CL-30 | Ejecución | `testPaymentRoundingForSplitAmountsAndUint256Maximum` | 499 y 2 por separado no cobran comisión. Una instrucción de 501 sí cobra una unidad. |
| CL-31 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | El prestatario ajeno a los pagos conserva disponible y posición completa. |
| CL-32 | Fuera de perfil | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | La garantía bloqueada es exclusivamente MockETH. El aislamiento del activo bloqueado y la imposibilidad de financiar el pago con participaciones se prueban en las ramas alcanzables. |
| CL-33 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Persisten los disponibles ETH, la garantía y la deuda de la posición y el número de participaciones. |
| CL-34 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testPaymentRejectsInvalidRecipientAndZeroThenAcceptsOneUnit` | Se rechazan saldo insuficiente, importe cero y destinatarios inválidos. El primer caso compara el estado completo. |
| CL-35 | Preparado | `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | El receptor preparado al máximo hace fallar el abono después del débito del emisor, que se revierte. |
| CL-36 | Preparado | `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | El pago falla al sumar ingresos después de abonar al receptor. Todos los saldos vuelven al estado anterior. |
| CL-37 | Preparado | `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer`, `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Se confirma la emisión normal y se prueba la reversión exterior posterior al registro. La implementación no tiene un registrador externo cuyo fallo pueda inyectarse por separado. |
| CL-38 | Preparado | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `test_AllMutationsUseTheSameCustodyLock` | Tras agotar el disponible se rechaza repetir el pago. La entrada también se rechaza con el candado ocupado. |
| CL-39 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus` | Dos instrucciones independientes de 1.000 generan dos eventos con los mismos campos y dos cargos efectivos. |
| CL-40 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Dos pagos válidos, rechazo y último pago se contrastan con los saldos inmediatos. La campaña recorre combinaciones de varias cuentas. |
| CL-41 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Lote vacío o sobredimensionado. La superficie pública solo declara pago individual. |
| CL-42 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Una lista de longitud uno seguiría requiriendo una entrada de lote ausente. |
| CL-43 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Varios destinatarios en una llamada quedan fuera de la ABI. |
| CL-44 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Destinatario repetido. La llamada representativa al lote revierte y el estado permanece igual. |
| CL-45 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Los pagos por lote con mezcla de activos carecen de punto de entrada. |
| CL-46 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | El lote representativo con cargos conjuntos mayores que el disponible no inicia una operación. |
| CL-47 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | No existe validación agregada en un lote; el límite de saldo para la instrucción individual se prueba en CL-11 a CL-13. |
| CL-48 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Fallo atómico de una instrucción dentro de un lote. La ABI no admite iniciar ese lote. |
| CL-49 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | La interfaz carece de modo parcial y de resultados por instrucción. |
| CL-50 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | Un lote fallido completo queda excluido antes de ejecutar movimientos. |
| CL-51 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | No se puede solicitar una comisión de lote. Sí se comprueba la comisión por pago individual. |
| CL-52 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | La suma de importes de un lote no se calcula en v0.4.0. |
| CL-53 | Ausencia ABI | `testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects` | No se alcanza un segundo elemento de lote. El rechazo del selector deja el estado anterior. |

## EC-03

[Planes y suscripciones](../chains/ec-03-planes-y-suscripciones.md)

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| INV-01 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Cada cuenta devuelve un único plan efectivo, incluso con más de una renovación anticipada. |
| INV-02 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals`, `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | Los eventos identifican la cuenta, el token y el intervalo pagado. El vencimiento coincide con los periodos comprados. |
| INV-03 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Una cuota íntegra sale de USD disponible, conserva el físico y se atribuye una sola vez a ingresos. |
| INV-04 | Ejecución | `testFuzzConfiguredFeeBoundsForBothPlans`, `testPaymentUsesPaidRateJustBeforeExpiryAndBasicRateAtExpiry` | La tabla de tarifas es comprobable y el pago en la frontera del vencimiento usa la tarifa vigente. |
| INV-05 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Se observan el segundo anterior, la igualdad con el fin excluido y el segundo posterior. |
| INV-06 | Ejecución | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee`, `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | Las renovaciones tempranas extienden desde el fin anterior. Las renovaciones exactas o tardías empiezan en su bloque. |
| INV-07 | Ejecución | `test_PaidTermsSurviveExpiryAndManualRenewals` | Cambiar la suscripción conserva la comisión de apertura y el tipo fijado en una posición ya abierta. |
| INV-08 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Contratar y renovar una cuenta conserva la vigencia y la caducidad de otra. |
| INV-09 | Preparado | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee`, `testUnfundedRenewalPreservesOriginalPeriodAndRevenue`, `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | Un fallo por saldo, por desbordamiento preparado o por cancelación exterior conserva ingreso, disponible y periodo. |

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| CL-01 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Una cuenta nueva tiene plan básico y caducidad cero; la selección de condiciones está definida para ambos planes. |
| CL-02 | Ejecución | `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | La contratación desde básico emite el periodo de 30 días y cobra 10 MockUSD. |
| CL-03 | Ejecución | `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | Contratar de nuevo antes de caducar revierte; una renovación válida requiere otra cuota. |
| CL-04 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation` | Los selectores de contratación y renovación de otra cuenta revierten incluso para el administrador. Ambas funciones públicas actúan sobre el remitente. |
| CL-05 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation`, `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | El plan arbitrario carece de selector y contratar estando ya activo se rechaza mediante el error del dominio. |
| CL-06 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched`, `testUnfundedRenewalPreservesOriginalPeriodAndRevenue` | La falta de saldo propio impide contratar o renovar y deja la cuota sin cobrar. |
| CL-07 | Preparado | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee`, `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | Un desbordamiento del retenido tras un débito y una cancelación exterior tras una compra válida revierten sus efectos. |
| CL-08 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Dos renovaciones se atribuyen al mismo titular en los eventos y su caducidad individual cambia mientras la de otro titular permanece igual. |
| CL-09 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Dos renovaciones contiguas emiten nuevos intervalos que empiezan en cada fecha pagada anterior. |
| CL-10 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Los eventos de los periodos se mantienen diferenciados y solo existe un indicador de plan efectivo por titular. |
| CL-11 | Fuera de perfil | `testNoAlternativeFundingPlanParametersOrCancellation` | El precio de un periodo es una constante de 10 MockUSD y no existe mutación para convertir la cuota en cero. |
| CL-12 | Ejecución | `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | La cuota de 10 pasa del disponible al retenido con el mismo token, titular e intervalo registrados. |
| CL-13 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched`, `testNoAlternativeFundingPlanParametersOrCancellation` | Una cuenta con ETH pero insuficiente USD no puede financiar la cuota. La variante de compra con token arbitrario tampoco existe. |
| CL-14 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | Añadir la última unidad de USD permite contratar y deja el disponible del titular a cero. |
| CL-15 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | Con una unidad menos que la cuota, la compra revierte y la garantía, deuda y participaciones siguen intactas. |
| CL-16 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | La compra correcta carga exclusivamente el disponible USD del titular y conserva las partidas de crédito y del fondo. |
| CL-17 | Ausencia ABI | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched`, `testNoAlternativeFundingPlanParametersOrCancellation` | No hay selector para elegir cartera u otra fuente. La compra con disponible insuficiente y ETH suficiente revierte. |
| CL-18 | Ejecución | `testUnfundedRenewalPreservesOriginalPeriodAndRevenue`, `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | El mecanismo de cobro es contable. Rechazos por falta de disponible y por suma fuera de rango impiden reconocer la cuota. |
| CL-19 | Ejecución | `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched`, `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | La cuota íntegra es indivisible. La cuenta con una unidad menos no obtiene un periodo y el evento exitoso refleja exactamente 10 MockUSD. |
| CL-20 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Los dos ingresos por pagos y la posterior cuota se reconstruyen por origen sin volver a sumar el saldo anterior. |
| CL-21 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Dos titulares compran y solo uno añade dos periodos. Los cuatro cobros iniciales suman 40 MockUSD. |
| CL-22 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation`, `testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched` | La ABI no admite compra en ETH y el contrato no emplea el saldo ETH del titular cuando faltan USD. |
| CL-23 | Preparado | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | Se prepara el retenido al límite menos la cuota, que alcanza uint256 máximo. Una unidad menos de margen revierte antes de completar el cobro. |
| CL-24 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Justo antes, en y después del vencimiento, el indicador es vigente, básico y básico respectivamente. |
| CL-25 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Se conserva la fecha anterior cuando el plan ha caducado y el indicador ya es falso. |
| CL-26 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | El reloj por sí solo no genera ingresos. El retenido sigue igual después de caducar. |
| CL-27 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | En el fin del primer periodo, el titular con renovaciones permanece activo y el otro queda en básico. |
| CL-28 | Ejecución | `testPaymentUsesPaidRateJustBeforeExpiryAndBasicRateAtExpiry` | Se consulta y paga en la víspera y en la caducidad. La segunda operación usa la tarifa básica. |
| CL-29 | Fuera de perfil | `testFuzzConfiguredFeeBoundsForBothPlans` | La configuración inválida no se alcanza con términos fijos definidos para las dos posibilidades del plan. |
| CL-30 | Ejecución | `testFuzzConfiguredFeeBoundsForBothPlans` | Se verifican las cuatro tarifas de cada plan y se comparan las comisiones con divisores enteros independientes. |
| CL-31 | Ejecución | `testSplitWithdrawalsAndExpiryUseEachOperationsFloor`, `testPaymentRoundingForSplitAmountsAndUint256Maximum` | Retiradas y pagos redondean la fracción por operación y computan neto como bruto menos comisión. |
| CL-32 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation`, `testFuzzConfiguredFeeBoundsForBothPlans` | El selector de sustitución de términos se rechaza y el perfil consultable sigue siendo el valor esperado. |
| CL-33 | Ejecución | `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | La renovación del día 29 empieza en el día 30 y termina en el día 60. |
| CL-34 | Ejecución | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee`, `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod` | Se comprueban una renovación en la fecha exacta y otra después de un intervalo ya caducado. |
| CL-35 | Ejecución | `testUnfundedRenewalPreservesOriginalPeriodAndRevenue` | Si no se cobra la segunda cuota, el primer periodo conserva su vencimiento y el retenido es solo 10. |
| CL-36 | Preparado | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals`, `test_AllMutationsUseTheSameCustodyLock` | Dos solicitudes expresas compran dos periodos independientes; con el candado ocupado ninguna renovación entra. |
| CL-37 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | El evento de la renovación anticipada incluye el inicio futuro y el nuevo fin. |
| CL-38 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation` | La baja anticipada carece de entrada. La solicitud representativa deja saldo y periodo iguales. |
| CL-39 | Ausencia ABI | `testNoAlternativeFundingPlanParametersOrCancellation` | El reembolso de suscripción y las modalidades de prorrateo quedan fuera de la superficie pública. |
| CL-40 | Preparado | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | El reloj preparado a menos de 30 días del máximo provoca desbordamiento del fin del periodo. No queda ningún efecto. |
| CL-41 | Ejecución | `test_PaidTermsSurviveExpiryAndManualRenewals` | El préstamo abierto al 8 % y 50 pb conserva esas condiciones al renovar y caducar. |
| CL-42 | Ejecución | `test_PaidTermsSurviveExpiryAndManualRenewals` | Una compra anterior a la apertura da neto y deuda coherentes con el plan pagado. |
| CL-43 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | Las dos renovaciones del proveedor no cambian la fecha del prestatario. |
| CL-44 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | En el mismo bloque el proveedor renovado conserva su plan y el prestatario aparece caducado. |
| CL-45 | Ejecución | `testEachManualRenewalPaysForItsOwnContiguousOrNewPeriod`, `testUnfundedRenewalPreservesOriginalPeriodAndRevenue` | Transiciones prohibidas y falta de saldo se rechazan sin cargo o renovación. |
| CL-46 | Preparado | `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | Al inducir un desbordamiento del ingreso posterior al débito, vuelve la fecha, el retenido y cada saldo anterior. |
| CL-47 | Preparado | `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | Una reversión exterior después de registrar la compra cancela el periodo y el cobro. No hay servicio externo de registro con fallo invocable. |
| CL-48 | Ejecución | `testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals` | La secuencia incluye dos titulares, renovaciones, caducidad y un intento sin fondos. Se comparan ambos planes y el retenido. |
| CL-49 | Preparado | `testPreparedUnpaidPeriodIsDetectableAgainstTheEmptyFeeHistory` | Una fecha futura preparada sin historial de cobros se detecta contra el saldo cero de la custodia. Dos planes efectivos simultáneos no son representables mediante el indicador y el único vencimiento. |

## EC-08

[Ingresos del protocolo](../chains/ec-08-ingresos-del-protocolo.md)

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| INV-01 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Los cobros identificados por origen incrementan el retenido una sola vez. Los intereses del fondo permanecen separados. |
| INV-02 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Para cada cobro muestreado el cargo coincide con el importe entregado más la comisión. |
| INV-03 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled`, `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Los ingresos se mantienen separados de fondos de usuarios, garantía y rendimiento del fondo. |
| INV-04 | Preparado | `testIncomeInOneInstanceCannotBeDrawnFromAnother`, `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome` | La dirección de custodia limita el respaldo propio. Una unidad de déficit preparada impide retirar. |
| INV-05 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | El bruto reconstruido a partir de los eventos menos las retiradas coincide por activo con el retenido. |
| INV-06 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | La tesorería elige un importe respaldado no superior al retenido y lo recibe íntegramente. |
| INV-07 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testTreasuryReceiptOneUnitShortRevertsAllAccounting` | La entrega se comprueba en custodia y destino. Una unidad menos medida revierte el descuento. |
| INV-08 | Ejecución | `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Una retirada con préstamo activo conserva los disponibles, la deuda, la garantía y las participaciones. |
| INV-09 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress`, `testFourProtocolRolesAndMinterHaveIndependentPermissions` | Cada rol distinto de tesorería queda rechazado y el destinatario de las operaciones autorizadas es fijo. |
| INV-10 | Preparado | `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition`, `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome`, `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | La reversión del cobro, de la salida ERC-20 o de la transacción exterior deja las partidas anteriores. |

| Identificador | Tipo | Prueba | Aserción o límite |
| --- | --- | --- | --- |
| CL-01 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | El evento de retirada de usuario identifica el bruto, el neto y la comisión en ETH. Se reconcilia el cobro con el retenido. |
| CL-02 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | El cobro en USD procede del pago interno y conserva el balance ERC-20. |
| CL-03 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | El evento de compra da la cuota positiva en USD, acumulada una sola vez. |
| CL-04 | Ejecución | `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower`, `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Una apertura fallida conserva el estado; la válida reparte la comisión de 10 entre 8 de ingresos y 2 de reserva. Las consultas de deuda no alteran el reparto. |
| CL-05 | Ejecución | `test_LiquidationReturnsSurplusToBorrower`, `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | La prima se entrega al liquidador y el interés vuelve al fondo. El retenido en esos escenarios cambia solo por la apertura. |
| CL-06 | Ejecución | `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Tras un año devengan 80 de interés mientras los ingresos reconocidos siguen en 8 y la reserva en 2. |
| CL-07 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | El pago de una unidad genera comisión cero tanto en el evento como en el acumulado. |
| CL-08 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Cada pago bruto de 501 registra una unidad mínima de ingreso. |
| CL-09 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce` | Se separan neto del destinatario y comisión de tesorería. El retenido sólo crece por la parte del protocolo. |
| CL-10 | Preparado | `testFalseAndRevertingOutboundTransferKeepAllLedgerEntries`, `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition` | Fallo de transferencia y desbordamiento preparado en el cobro de origen revierten los saldos y el ingreso. |
| CL-11 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | La ABI no expone el registro manual de ingresos. El selector representativo revierte incluso para el administrador. |
| CL-12 | Ausencia ABI | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | El token y la cantidad provienen del evento de origen. El registro independiente con otro token o importe carece de entrada. |
| CL-13 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Se cuentan exclusivamente los eventos económicos. El número e importe de cobros concilian con las retiradas y el retenido final. |
| CL-14 | Ejecución | `testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus`, `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Dos pagos con los mismos datos arrojan dos registros y dos incrementos de una unidad en el escenario de conciliación. |
| CL-15 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken`, `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Ni el activo homónimo ni un token desconocido permiten registrar ingresos mediante una operación admitida. |
| CL-16 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Con depósitos y antes del primer cobro, los dos retenidos son cero. Intentar retirar una unidad revierte. |
| CL-17 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Dos pequeños pagos, un pago de comisión cero y una cuota generan un bruto USD acumulado de 10.000.002 unidades. |
| CL-18 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Los libros reconstruidos por token conservan 10.000.002 unidades USD y dos unidades ETH sin convertir decimales. |
| CL-19 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | La primera retirada deja una unidad en USD. El historial bruto se reconstruye de los eventos originales. |
| CL-20 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Al retirar el resto, el retenido queda a cero y las sumas de cobros originales y retiradas coinciden por token. |
| CL-21 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | El reembolso o ajuste de un ingreso cobrado queda excluido; la llamada representativa no altera el estado. |
| CL-22 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | También después de la retirada se rechaza un ajuste con signo del ingreso. |
| CL-23 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Se rechaza el selector de migración de ingresos. La ABI no expone sustitución de custodia. |
| CL-24 | Preparado | `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition`, `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | El límite se ejerce sobre el retenido almacenado. Los eventos individuales no tienen un acumulador histórico Solidity con límite global. |
| CL-25 | Preparado | `testPreparedRetainedDisagreesWithRecordedOriginAndCannotCreateBacking` | El histórico de un evento de cuota se contrasta con un retenido preparado una unidad mayor. La divergencia y el déficit son observables. |
| CL-26 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | La custodia puede mantener 10 MockUSD de usuario y cero ingresos retirables. |
| CL-27 | Ejecución | `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Se contrasta la conservación de otras partidas cuando se retira el ingreso neto de apertura con un préstamo y participaciones vivos. |
| CL-28 | Ejecución | `testSurplusNeitherCreatesRevenueNorPreventsDisablingVacantAsset` | La transferencia directa aumenta el físico pero no permite una retirada de ingresos. |
| CL-29 | Ejecución | `testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken` | Las donaciones se mantienen como excedente y el cobro de una unidad se atribuye solo a la retirada válida. |
| CL-30 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Con custodia igual al total de ingresos y disponible cero, se puede retirar todo hacia el destino fijo. |
| CL-31 | Preparado | `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome` | Una unidad de déficit deja el saldo contable propio registrado, pero la retirada revierte. |
| CL-32 | Preparado | `testIncomeInOneInstanceCannotBeDrawnFromAnother`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Se concilia una sola custodia por instancia. Ni siquiera otro mercado con físico propio puede cargar el ingreso del primero. |
| CL-33 | Ejecución | `testIncomeInOneInstanceCannotBeDrawnFromAnother` | El segundo despliegue tiene los mismos tokens y la misma tesorería, pero su retenido es cero incluso tras recibir tokens; la retirada allí revierte. |
| CL-34 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Cuando solo quedan ingresos retenidos, la baja del token falla y sigue habilitado. |
| CL-35 | Ejecución | `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | La devolución de 80 de interés deja la caja en 2.080 y no incrementa el retenido. |
| CL-36 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress`, `testFourProtocolRolesAndMinterHaveIndependentPermissions` | El intento de un actor distinto de tesorería revierte por identidad sin descontar el importe. |
| CL-37 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | El administrador recibe el error de autorización al retirar ingresos y la tesorería sí puede hacerlo. |
| CL-38 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled`, `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | La retirada solo recibe token e importe. La versión con beneficiario elegido se rechaza y el abono real se observa en tesorería. |
| CL-39 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Se rechaza el importe cero antes de descontar o transferir. |
| CL-40 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Se retira una unidad USD, con reducción y abono por una unidad exacta. |
| CL-41 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal` | Una retirada del retenido menos una unidad deja esa unidad consultable. |
| CL-42 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Se retira el saldo exacto y el retenido final es cero. |
| CL-43 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | Una unidad por encima del retenido se rechaza pese a existir reservas ajenas en custodia. |
| CL-44 | Preparado | `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome` | Se prepara un físico menor que la salida solicitada. Revierte la transferencia y se conserva el retenido. |
| CL-45 | Preparado | `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome` | El físico supera la salida pequeña, pero dejaría un déficit en las reservas restantes. La comprobación final revierte. |
| CL-46 | Ejecución | `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress`, `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | La custodia y el retenido disminuyen por el importe íntegro y los disponibles y la posición ajenos se conservan. |
| CL-47 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | Un activo desconocido produce rechazo sin usar USD de sustituto. |
| CL-48 | Ausencia ABI | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled` | La dirección de tesorería es inmutable. El intento de cambiarla no da permiso ni redirige la retirada. |
| CL-49 | Preparado | `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome` | Se simulan retorno falso y reversión de la transferencia después del débito de ingresos. Ambos intentos dejan iguales las partidas. |
| CL-50 | Preparado | `testTreasuryReceiptOneUnitShortRevertsAllAccounting` | Una unidad menos observada en el destino revierte la salida aun cuando el token haya confirmado la transferencia. |
| CL-51 | Ejecución | `testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals` | Se retira con deuda y garantía activas, efectivo del prestatario y participaciones. Se comparan el préstamo íntegro y la caja. |
| CL-52 | Ejecución | `testPaymentMovesOnlyTheGrossAndAttributesItsFeeOnce`, `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | El origen disminuye el disponible por el bruto. La posterior retirada de tesorería no altera el disponible del usuario. |
| CL-53 | Ejecución | `testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled`, `testOnlyTreasuryCanWithdrawRetainedFundsToItsOwnAddress` | Los intentos por token, importe o autorización fallan antes de confirmar ingreso o salida. |
| CL-54 | Preparado | `testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition`, `testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee` | El retenido preparado al límite falla después del débito del pago o de la renovación. Vuelven bruto, neto, periodo e ingreso a sus valores anteriores. |
| CL-55 | Preparado | `testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome`, `testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer` | Una insuficiencia de respaldo final y una reversión exterior tras una salida exitosa restauran la transferencia física y el retenido. |
| CL-56 | Preparado | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `test_AllMutationsUseTheSameCustodyLock` | Un segundo retiro después de vaciar los ingresos se rechaza y la entrada queda bloqueada con el candado ocupado. |
| CL-57 | Ejecución | `testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal`, `testSurplusNeitherCreatesRevenueNorPreventsDisablingVacantAsset`, `testModelFollowsBothClosuresAndFinalTreasuryOutflows` | Se reconcilian cobros y retiros por token, y el modelo verifica una secuencia con donación, crédito, devolución, liquidación y retiros. |

## Archivos de prueba

- [test/integration/MarketLifecycle.t.sol](../../test/integration/MarketLifecycle.t.sol)
- [test/invariant/Accounting.t.sol](../../test/invariant/Accounting.t.sol)
- [test/regression/CreditBoundaries.t.sol](../../test/regression/CreditBoundaries.t.sol)
- [test/sanity/Deployment.t.sol](../../test/sanity/Deployment.t.sol)
- [test/security/Permissions.t.sol](../../test/security/Permissions.t.sol)
- [test/security/SharedGuard.t.sol](../../test/security/SharedGuard.t.sol)
- [test/unit/Accounts.t.sol](../../test/unit/Accounts.t.sol)
- [test/validation/AccountsCases.t.sol](../../test/validation/AccountsCases.t.sol)
- [test/validation/PaymentPlanCases.t.sol](../../test/validation/PaymentPlanCases.t.sol)
- [test/validation/RevenueCases.t.sol](../../test/validation/RevenueCases.t.sol)
