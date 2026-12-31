# Trazabilidad del fondo y del crédito

Esta matriz acompaña las fichas EC-04 a EC-07. Cada fila reúne casos que comparten una aserción o una exclusión de diseño. Los preestados sintéticos se construyen con un contrato de prueba o con almacenamiento de Foundry. El modelo stateful comprueba las secuencias generadas y las pruebas de frontera fijan los importes indicados. Una exclusión de la ABI comprueba las firmas disponibles, sin contar como ejecución de una operación hipotética.

Ejecuta `forge test` y `python script/verify/market_abi.py` desde la raíz. Los recibos se comprueban con `python script/verify/acceptance.py`. [Contabilidad agregada y límites de ventana](../../test/regression/Portfolio.t.sol) · [Mercado de 1 000 posiciones](../../script/verify/capacity.py) [Pruebas de frontera nuevas](../../test/validation/PoolAndCreditCases.t.sol) · [Modelo independiente](../../test/support/EconomicHandler.sol) · [Superficie pública](../../script/verify/market_abi.py)

## EC-04

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| INV-01, INV-02, INV-06, INV-09 | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Custodia, saldos y suma de participaciones por cuenta frente al modelo. |
| INV-03, INV-04, INV-05 | `testPoolUnitsRoundingCashAndAtomicity`, `testExitBeforeAndAfterLiquidationSharesTheSameMarkedLoss`, `testEverySecondMatchesIndividualRoundingAndCrossing`, `testFullMarketCapAcrossPackedWordsAndLosses` | El valor previo determina las unidades y la caja limita el reembolso. |
| INV-07, INV-08 | `testInterestFirstOneUnitAndRepaymentAtExecution`, `test_AcceptanceWithLossAndFinalExternalWithdrawals` | El cobro reclasifica interés en caja. El deterioro sin cobertura reduce el patrimonio antes del cierre. |
| INV-10 | `testPoolUnitsRoundingCashAndAtomicity`, `testSyntheticAccountingFaultsRollbackAllLegs`, `testRollbackRestoresBothWindowsAfterRepaymentOrLiquidation`, `testUnfinishedValuationBlocksOnlyDependentOperations` | Un fallo previo o tardío revierte las partidas del fondo. |

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| CL-01, CL-05, CL-07, CL-08, CL-11, CL-15–CL-18, CL-23–CL-26, CL-29–CL-33, CL-45, CL-47 | `testPoolUnitsRoundingCashAndAtomicity`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | El modelo comprueba orden, solicitudes por titular y suma pendiente. El saldo propio financia el aporte. Se redondea por operación. Se verifican emisiones, caja exacta, rechazos, reembolsos parciales y último proveedor. |
| CL-02, CL-03, CL-20, CL-42 | `testPoolInconsistentStatesAndOverflow` | Preestado sintético del módulo. Con suministro y patrimonio incompatibles, se rechaza la emisión. Con patrimonio cero el reembolso positivo redondea a cero. Una baja mayor que el patrimonio exigiría una deuda ajena al fondo. |
| CL-04, CL-06, CL-27, CL-48, CL-49 | `testPoolUnitsRoundingCashAndAtomicity` | La emisión nula falla incluso después de un débito provisional. La caja y las participaciones permanecen íntegras tras una retirada rechazada. |
| CL-09, CL-10, CL-12–CL-14, CL-28, CL-34, CL-35 | `market_abi.py`, `testProviderAndBorrowerPermissionsRemainBoundToTheirOwners`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | La firma fija MockUSD, titular y destino. El aporte y el reembolso son traspasos internos exactos. Los ingresos y las reservas ajenas se concilian por separado. No existe una comisión configurable de fondo. |
| CL-19 | `invariant_CustodyPositionsAndEquityMatchIndependentModel`, `testOneWeiCollateralLiquidationAndLaterSurplus` | Las donaciones se concilian como excedentes y quedan fuera del patrimonio que se usa para emitir participaciones. |
| CL-21 | `testWidePoolMintAndRedemption`, `testPoolInconsistentStatesAndOverflow` | Multiplicación ancha en ambas direcciones. La suma de aporte y patrimonio fuera de rango revierte. |
| CL-22, CL-40, CL-43 | `testExitBeforeAndAfterLiquidationSharesTheSameMarkedLoss`, `test_AcceptanceWithLossAndFinalExternalWithdrawals` | En ambos órdenes se reembolsan 751 a cada proveedor. El deterioro de 500 se descuenta una sola vez, con cobertura de 2. En el escenario integral se reconoce interés y posteriormente pérdida antes de reembolsar. |
| CL-36–CL-39 | `testInterestFirstOneUnitAndRepaymentAtExecution` | El principal e interés reconocidos pasan a caja al cobrarse. Al cobrar un crédito sin deterioro se conserva el patrimonio y no llega a tesorería. |
| CL-41, CL-44 | `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `test_AcceptanceWithLossAndFinalExternalWithdrawals` | El cierre elimina el activo del cálculo. Reutilizar un ID cerrado falla y el patrimonio refleja una sola baja. |
| CL-46 | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | El modelo suma las participaciones individuales y las coteja con el suministro. La divergencia es un fallo de la aserción, sin mecanismo público de reparación. |
| CL-50, CL-51 | `testSyntheticAccountingFaultsRollbackAllLegs` | Se fuerza un desbordamiento después de quemar participaciones. La reversión conserva caja y suministro. No existe un registrador externo que pueda fallar por separado. |
| CL-52 | `test_AllMutationsUseTheSameCustodyLock`, `testPoolUnitsRoundingCashAndAtomicity` | El cerrojo compartido impide entrar de nuevo. Los saldos y las participaciones limitan cada llamada sucesiva. |
| CL-53 | `invariant_CustodyPositionsAndEquityMatchIndependentModel`, `test_AcceptanceWithLossAndFinalExternalWithdrawals`, `testPoolUnitsRoundingCashAndAtomicity` | Conciliación de secuencias y retroceso de una salida con caja insuficiente. |

## EC-05

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| INV-01, INV-02, INV-06, INV-09 | `testWalletTokensCannotPayOrPledge`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Garantía propia efectivamente bloqueada y aislamiento por posición. |
| INV-03, INV-07, INV-08 | `test_ExactLtvAndOneUnitAcrossBothThresholds`, `test_StaleOracleDoesNotBlockRepaymentOrAllowLiquidation`, `testOpenUsesCurrentPriceCashCollateralAndWholeUnits` | LTV, escalas y validez del último precio al ejecutar. |
| INV-04, INV-10 | `testOpenUsesCurrentPriceCashCollateralAndWholeUnits`, `testSubscriptionDiscountComesFromFeesOnly`, `test_AcceptanceWithLossAndFinalExternalWithdrawals` | El principal bruto se distribuye entre neto, reserva e ingreso. El descuento de apertura mantiene la curva de interés común. |
| INV-05 | `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower`, `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `testModifiedPrefixSwapAndUnprocessedClose` | Un solo ID activo por titular y un ID nuevo al reabrir. |
| INV-11 | `test_PaidTermsSurviveExpiryAndManualRenewals` | Se conservan tasa y comisión originales. |
| INV-12 | `testSyntheticAccountingFaultsRollbackAllLegs`, `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower` | Fallo tardío del ingreso y fallo de bloqueo revierten el préstamo. |

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| CL-01–CL-04, CL-30 | `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower`, `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `testModifiedPrefixSwapAndUnprocessedClose`, `testOneWeiCollateralLiquidationAndLaterSurplus` | El identificador activo bloquea otra apertura. El cierre libera la cuenta. La parcial conserva el ID. Los ID de posiciones cerradas permanecen distintos. |
| CL-05, CL-07, CL-12–CL-14, CL-17–CL-19, CL-39 | `testRescueAndReleaseAtExactOpeningLimit`, `testOnlyOwnerCanAdjustActiveLoan`, `testWalletTokensCannotPayOrPledge`, `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower` | El único origen de garantía es el disponible propio en MockETH. El desembolso va al disponible propio en MockUSD. El titular puede añadir garantía y retirar el exceso bajo el LTV de apertura. El bloqueo no admite otra obligación. |
| CL-06 | `test_AllMutationsUseTheSameCustodyLock`, `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower` | Dos llamadas se serializan. La segunda apertura falla y el cerrojo cubre la entrada anidada. |
| CL-08–CL-11, CL-25–CL-29, CL-35–CL-38, CL-40, CL-41 | `testPostDrawCeilingAndFixedRate`, `testOpenUsesCurrentPriceCashCollateralAndWholeUnits`, `test_ExactLtvAndOneUnitAcrossBothThresholds`, `testOneWeiCollateralLiquidationAndLaterSurplus` | Ceros, unidades mínimas, garantía insuficiente por una unidad, frontera de LTV y rechazo al agotar la caja por el límite de utilización. El mercado usa escalas 6/18 y admite una comisión redondeada a cero. |
| CL-15, CL-16, CL-21, CL-54 | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | El modelo independiente reconcilia custodia real, deuda y garantía por prestatario tras operaciones y cambios de precio. Un déficit de custodia rompe esa comprobación. |
| CL-20, CL-48 | `testInterestFirstOneUnitAndRepaymentAtExecution` | La devolución parcial conserva la garantía. Al saldar la deuda restante, la garantía íntegra vuelve al disponible. |
| CL-22–CL-24, CL-33, CL-34 | `test_ZeroPricePublicationPreservesThePreviousQuoteAndTime`, `testNoPriceCannotOpenAndOneUnitShortCannotRepayAll`, `test_StaleOracleDoesNotBlockRepaymentOrAllowLiquidation`, `testPriceRevaluationExpiryAndObservedDebtAtExecution` | Precio ausente, cero y caducado. El precio posterior gobierna la siguiente operación. Una subida de precio conserva la deuda y el patrimonio nominal. |
| CL-31, CL-42, CL-43, CL-45 | `test_AcceptanceWithLossAndFinalExternalWithdrawals`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | El fondo desembolsa el bruto. El neto queda disponible, la comisión va una vez a ingresos y la deuda se inicia por el mismo bruto. |
| CL-32 | `testLiquidationWithWideRecoveryQuote`, `testLiquidationWithWideCollateralAward` | Las posiciones de prueba se abren con operandos que hacen desbordar un producto intermedio de 256 bits. |
| CL-44 | `market_abi.py`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Exclusión de configuración. Las tarifas fijas son 100 o 50 pb. Para un principal positivo su aplicación redondeada hacia abajo siempre deja un neto positivo. |
| CL-46, CL-47 | `test_PaidTermsSurviveExpiryAndManualRenewals`, `testPriceRevaluationExpiryAndObservedDebtAtExecution` | La apertura posterior a la caducidad toma las condiciones básicas. Una posición anterior conserva tasa y comisión pese a caducidad y renovaciones posteriores. |
| CL-49, CL-51 | `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower`, `testOpenUsesCurrentPriceCashCollateralAndWholeUnits` | La validación del importe, caja o garantía revierte el intento. El fallo de bloqueo posterior al alta provisional no deja deuda ni ingreso. |
| CL-50, CL-52, CL-53 | `testSyntheticAccountingFaultsRollbackAllLegs` | Se satura el contador de ingreso de forma sintética. El fallo tardío revierte el alta, bloqueo, desembolso y retención. La emisión del evento no depende de un servicio externo. |

## EC-06

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| INV-01–INV-03, INV-07 | `testFuzzPiecewiseSimpleInterest`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Interés simple con resto, deuda derivada y avance temporal por prestatario. |
| INV-04–INV-06, INV-09 | `testInterestFirstOneUnitAndRepaymentAtExecution`, `testUnfundedRepayAndLiquidationPreservePosition` | Cada abono cubre interés antes que principal y pasa completo a caja. Se rechaza el exceso. |
| INV-08 | `test_PaidTermsSurviveExpiryAndManualRenewals` | Las condiciones no cambian al vencer el plan. |
| INV-10, INV-11 | `testInterestFirstOneUnitAndRepaymentAtExecution`, `testSyntheticAccountingFaultsRollbackAllLegs` | Liberación solo al cerrar y reversión ante un fallo tardío. |

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| CL-01, CL-04–CL-08, CL-15, CL-22, CL-23, CL-47, CL-55 | `testFuzzPiecewiseSimpleInterest`, `testInterestFirstOneUnitAndRepaymentAtExecution`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | La proyección y el resto se comparan con el numerador independiente por intervalo, antes y después de pagos. Las lecturas no cambian la referencia. El tiempo transcurrido devenga sobre el principal pendiente. |
| CL-02, CL-03, CL-09, CL-56 | `testSyntheticInterestBoundaries`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Preestados sintéticos de tasa cero, principal cero o referencia futura. La referencia futura revierte. La deuda pública se deriva de sus componentes y el modelo comprueba la igualdad. |
| CL-10 | `testInterestOnLargePrincipal` | Interés y resto exactos con un numerador ancho. |
| CL-11, CL-14, CL-29, CL-33, CL-40, CL-42 | `market_abi.py`, `testInterestFirstOneUnitAndRepaymentAtExecution` | Tasa sin signo y fija. Cada devolución usa MockUSD interno, primero intereses y después principal. La API no acepta comisiones añadidas, destino, token o desbloqueo parcial. |
| CL-12 | `test_PaidTermsSurviveExpiryAndManualRenewals` | Las condiciones originales sobreviven a cambios de plan. |
| CL-13, CL-17–CL-21, CL-30, CL-34–CL-39, CL-41, CL-43, CL-45 | `testInterestFirstOneUnitAndRepaymentAtExecution`, `testPoolUnitsRoundingCashAndAtomicity` | Se contrastan caja, tesorería, deuda y garantía tras pagar una unidad, intereses exactos, parte del principal y la última unidad. |
| CL-16, CL-24, CL-26, CL-49 | `testUnfundedRepayAndLiquidationPreservePosition`, `test_OpeningIsAtomicAndOnlyOneLoanCanRemainActivePerBorrower` | Cero y exceso revierten. El importe se acota por la deuda antes de aplicar la distribución, lo que impide reducir un componente por debajo de cero. |
| CL-25 | `testPriceRevaluationExpiryAndObservedDebtAtExecution` | Un pago basado en la consulta antigua cubre los nuevos intereses y deja principal. |
| CL-27, CL-46, CL-53 | `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `testUnfundedRepayAndLiquidationPreservePosition`, `test_AllMutationsUseTheSameCustodyLock` | Las llamadas sobre deuda cerrada y la reentrada revierten. La liquidación es atómica y carece de una fase pública intermedia. |
| CL-28, CL-31, CL-32 | `testProviderAndBorrowerPermissionsRemainBoundToTheirOwners`, `testNoPriceCannotOpenAndOneUnitShortCannotRepayAll`, `testWalletTokensCannotPayOrPledge` | El prestatario es el único pagador. Ni un saldo corto por una unidad ni tokens externos aprobados bastan para saldar el préstamo. |
| CL-44, CL-54 | `testIndependentRemaindersAndRemovingAnActivePosition`, `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Cerrar una posición elimina únicamente su garantía y su deuda. El modelo comprueba el resto de las cuentas. |
| CL-48, CL-50–CL-52 | `testUnfundedRepayAndLiquidationPreservePosition`, `testSyntheticAccountingFaultsRollbackAllLegs` | Un débito insuficiente revierte el cálculo provisional. El fallo sintético al liberar garantía después de cobrar revierte caja, deuda, disponibles y cierre. No existe un registrador externo. |

## EC-07

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| INV-01, INV-02 | `test_ExactLtvAndOneUnitAcrossBothThresholds`, `test_StaleOracleDoesNotBlockRepaymentOrAllowLiquidation` | Precio vigente y desigualdad estricta al ejecutar. |
| INV-03, INV-04, INV-06, INV-07 | `test_LiquidationReturnsSurplusToBorrower`, `testLiquidationWithWideCollateralAward`, `testOneWeiCollateralLiquidationAndLaterSurplus` | Deuda y garantía cuadran en ambas ramas de recuperación y en el límite de un wei. |
| INV-05 | `testFuzzPreviewMatchesFundsAndResidualHealth`, `testBelowTwoTokensRequiresFullSettlement`, `testExactlyTwoTokensMayLeaveOneToken` | La parcial obligatoria evita deuda residual inferior a un token y conserva la salud tras redondear. |
| INV-08, INV-09, INV-10, INV-11 | `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `test_AcceptanceWithLossAndFinalExternalWithdrawals`, `acceptance.py` | Cierre único, recuperación y baja coinciden con recibo, caja, patrimonio y participaciones. |
| INV-12 | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | La liquidación no altera deuda ni garantía de otra cuenta. |
| INV-13 | `testSyntheticAccountingFaultsRollbackAllLegs`, `testUnfundedRepayAndLiquidationPreservePosition` | El débito insuficiente o el fallo tardío de abono revierten el resultado. |

| Identificadores | Evidencia | Propiedad o motivo de exclusión |
| --- | --- | --- |
| CL-01–CL-04, CL-09, CL-10 | `test_ExactLtvAndOneUnitAcrossBothThresholds`, `testPriceRevaluationExpiryAndObservedDebtAtExecution` | La comparación usa el precio efectivo y las escalas de ambos tokens. La igualdad al 75 % protege la posición. Cruzar el límite permite el cierre. |
| CL-05, CL-06, CL-41, CL-44, CL-50, CL-52, CL-58, CL-59 | `testProviderAndBorrowerPermissionsRemainBoundToTheirOwners`, `test_ClosedIdCannotSettleAnotherLoanAndInsufficientCashIsAtomic`, `testUnfundedRepayAndLiquidationPreservePosition`, `test_AllMutationsUseTheSameCustodyLock` | Se rechazan autoliquidación, reentrada, repetición y liquidación o devolución después de un cierre. La garantía y recuperación solo se asignan una vez. |
| CL-07, CL-08 | `test_StaleOracleDoesNotBlockRepaymentOrAllowLiquidation`, `test_ZeroPricePublicationPreservesThePreviousQuoteAndTime`, `testOneWeiCollateralLiquidationAndLaterSurplus` | Sin precio válido no se puede abrir una posición. La publicación cero revierte. La caducidad bloquea el cierre forzoso y el valor positivo subunidad se prueba con un wei. |
| CL-11 | `testLiquidationWithWideRecoveryQuote`, `testLiquidationWithWideCollateralAward` | Productos de recuperación y adjudicación más anchos que el resultado. Se contrasta el entero redondeado y la garantía devuelta. |
| CL-12, CL-13, CL-15, CL-18, CL-20, CL-39, CL-40, CL-43, CL-45, CL-49, CL-51, CL-60 | `testUnfundedRepayAndLiquidationPreservePosition`, `test_AcceptanceWithLossAndFinalExternalWithdrawals`, `acceptance.py` | El tiempo aumenta la deuda. La pérdida bruta es la deuda menos el repago cuando se agota la garantía. Se contrastan caja, participaciones, adjudicación y los campos del evento de liquidación con recibos Anvil. |
| CL-14, CL-16, CL-54–CL-57 | `testUnfundedRepayAndLiquidationPreservePosition`, `testSyntheticAccountingFaultsRollbackAllLegs` | Con saldo corto se revierte la liquidación. Un fallo inducido en el abono de garantía posterior al débito revierte recuperación, caja, pérdida y cierre. El evento final carece de una llamada externa. |
| CL-17, CL-19, CL-27–CL-33, CL-36, CL-42 | `testHalfThenSecondShockAndBadDebt`, `testBoundedLiquidationRejectsQuoteDriftAndExpiry`, `testOpeningPauseKeepsLiquidationsAndPartialFundingAtomic`, `testLiquidationWithWideCollateralAward`, `test_LiquidationReturnsSurplusToBorrower` | Ambas entradas usan la misma decisión. Los límites solo pueden cancelar la ejecución. Se comprueba una segunda caída, el reparto, la reserva y la reversión por saldo insuficiente. |
| CL-21, CL-22, CL-25, CL-26, CL-37, CL-46 | `test_LiquidationReturnsSurplusToBorrower`, `testLiquidationWithWideRecoveryQuote` | Liquidación con recuperación íntegra. La prima está incluida en la adjudicación y el resto vuelve al prestatario. |
| CL-23, CL-53 | `invariant_CustodyPositionsAndEquityMatchIndependentModel` | Se cotejan la custodia por token y las posiciones de cada cuenta. Un estado físico sin respaldo rompe el modelo. |
| CL-24, CL-34, CL-35, CL-48 | `testOneWeiCollateralLiquidationAndLaterSurplus`, `testLiquidationWithWideCollateralAward` | Se prueba una garantía de un wei que agota la posición, con pago mínimo entero y retirada externa posterior. Una donación tras el cierre queda fuera del patrimonio. |
| CL-38 | `testSyntheticAccountingFaultsRollbackAllLegs` | Un fallo de asignación en la acreditación sintética revierte la liquidación. |
| CL-47 | `testPoolInconsistentStatesAndOverflow`, `testUnfundedRepayAndLiquidationPreservePosition` | Exclusión en un cierre ordinario. Con deuda, precio y garantía positivos se recupera al menos una unidad. La baja es menor que la deuda incluida en el patrimonio. El patrimonio cero se ensaya en el módulo de fondo. |
