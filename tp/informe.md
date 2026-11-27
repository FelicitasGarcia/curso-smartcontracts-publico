# Trabajo final — Explicá una vulnerabilidad

## Ethereum · E6 — Reentrancy

### 1. ¿Qué es la vulnerabilidad?
Un ataque de Reentrancy explota una vulnerabilidad en contratos los cuales dentro de una función realizan una llamada a otro contrato antes de actualizar su propio estado. Esto le permite al contrato llamado volver a llamar a la función y repetir acciones usando el mismo estado. 

Un ejemplo usando un diagrama donde se ven los llamados recursivos, basados en el Vault Vulnerable que vimos en clase: 

```mermaid
%%{init: {'sequence': {'mirrorActors': false}}}%%
sequenceDiagram
    participant A as Contrato A (Vault)<br/>Balance = 1 ETH<br/>balances[B] = 0 ETH
    participant B as Contrato B (atacante)<br/>Balance = 1 ETH

    B->>+A: deposit() con 1 ETH
    Note over A: Balance = 2 ETH<br/>balances[B] = 1 ETH
    A-->>-B: Termina el depósito
    Note over B: Balance = 0 ETH

    B->>+A: withdraw() (1ª llamada)
    A->>+B: call con 1 ETH
    Note over A: Balance = 1 ETH<br/>balances[B] = 1 ETH
    Note over B: Balance = 1 ETH

    B->>+A: withdraw() (2ª llamada, reentrada)
    A->>+B: call con 1 ETH
    Note over A: Balance = 0 ETH<br/>balances[B] = 1 ETH
    Note over B: Balance = 2 ETH

    B-->>-A: Termina receive() (2ª)
    Note over A: Balance = 0 ETH<br/>balances[B] = 0 ETH
    A-->>-B: Termina withdraw() (2ª)

    B-->>-A: Termina receive() (1ª)
    Note over A: Balance = 0 ETH<br/>balances[B] = 0 ETH
    A-->>-B: Termina withdraw() (1ª)

    Note over A: Balance = 0 ETH<br/>balances[B] = 0 ETH<br/>Variación neta de A = -1 ETH
    Note over B: Balance = 2 ETH
```

Por medio de este tipo de ataques, un atacante puede vaciar los fondos de un contrato. En el ataque a The DAO del 17 de junio de 2016, el atacante repitió una operación antes de que el contrato actualizara su estado y desvió ETH hacia una DAO secundaria. [Comunicado original de la Ethereum Foundation](https://blog.ethereum.org/2016/06/17/critical-update-re-dao-vulnerability).

### 2. ¿Por qué es posible en el modelo de ejecución de Ethereum?
En Ethereum, los contratos pueden llamarse entre sí de forma síncrona. Al hacer una llamada externa, el contrato que llama cede temporalmente el control. Mientras esa llamada sigue pendiente, el contrato llamado puede volver a invocar al primero dentro de la misma transacción. Si el contrato original todavía no actualizó su estado, la llamada anidada puede usar los valores anteriores y permitir que una operación se ejecute más veces de las previstas.

### 3. Ejemplo mínimo en Solidity

El ejemplo que elegimos es el de Libertify, que está en el libro Mastering Ethereum.

En resumen, el protocolo de Libertify permitía usar tokens para invertir en un pool compartido de dos activos, por ejemplo WETH y USDT.
Un usuario deposita WETH y recibe tokens de participación que puede canjear por la parte que le corresponde de ambos activos. El protocolo convertía una parte de los WETH del usuario en USDT para mantener la proporción objetivo entre ambos activos (en nuestro ejemplo simplificado, mitad y mitad).

Cuando el usuario quiere retirar sus fondos, canjea sus tokens de participación y recibe el porcentaje del pool actual que le corresponde.

El vault permite invertir en WETH y mantener una parte del capital en USDT. Si el precio de WETH baja y USDT mantiene su valor, el valor de la participación en el fondo cae en menor proporción que el precio de WETH.

Supongamos que 1 WETH vale USD 1.000 y 1 USDT vale USD 1. Antes del depósito, el vault tiene 0,9 WETH y 900 USDT, que valen en conjunto USD 1.800, y hay 90 participaciones en circulación. Cada participación vale USD 20 (1.800 ÷ 90). Si un usuario deposita **0,2 WETH**, valuados en USD 200, recibe **10 participaciones nuevas** (200 ÷ 20). Después del depósito hay 100 participaciones en total. Como el usuario tiene 10 de esas 100, le corresponde el **10% del fondo**.

En el ejemplo, el vault intercambia 0,1 WETH del depósito por 100 USDT y conserva el resto en WETH.

Si después el precio de WETH sube a USD 1.500, el fondo pasa a valer USD 2.500 (1 × 1.500 + 1.000) con los mismos saldos y las mismas 100 participaciones en circulación, así que cada participación vale USD 25 (2.500 ÷ 100). Al canjear sus 10 participaciones, el usuario recibe el 10% de ambos saldos, es decir, **0,1 WETH y 100 USDT**. En conjunto valen **USD 250**, USD 50 más de lo que aportó.

- **Código original:** [LibertiVault, implementación verificada en PolygonScan](https://polygonscan.com/address/0x089d9868b58eF37D5804281e106d9B7E71A4D05f#code) (funciones `deposit` y `_deposit`).
- **Nuestra versión mínima:** [LibertiVaultVulnerable.sol](ethereum/src/LibertiVaultVulnerable.sol).

#### El ataque en el contrato original

Para cambiar WETH por USDT, el vault llama al [router de 1inch](https://polygonscan.com/address/0x1111111254fb6c44bAC0beD2854e76F90643097d#code). El router no hace el intercambio por sí mismo: recibe por parámetro la dirección de otro contrato (el *executor*), lo llama para que lo haga y verifica que le entregue los USDT. El vault asume que será un contrato honesto de 1inch, pero esa dirección viaja en el calldata que arma quien deposita y el vault no la verifica.

Un atacante puede poner ahí un contrato propio que, al ser llamado, primero vuelva a llamar a `deposit` y después entregue los USDT. El depósito interno aumenta `totalSupply`, y el externo calcula las participaciones con ese `supply` nuevo y el `nav` que había guardado antes. Así el atacante recibe más participaciones de las que le corresponden.

#### El código de la versión mínima

Para quedarnos solo con lo necesario para mostrar la vulnerabilidad, simplificamos el contrato original:

- **Precios fijos.** El original consulta un oráculo. Acá asumimos que 1 WETH siempre vale USD 1.000 y 1 USDT vale USD 1, por lo que la tasa de cambio entre ambos también es fija.
- **Participaciones para quien llama.** El `deposit` original recibe a qué dirección mintearle las participaciones (`receiver`). En nuestra versión siempre son para quien llama al contrato.
- **`ISwapper` en lugar de calldata.** El original recibe `data`, el calldata del swap para el router de 1inch, donde quien deposita indica el contrato que lo va a ejecutar. Acá se recibe directamente ese contrato como un `ISwapper`: una interfaz con una única función, `swap(amountIn)`. El vault le envía los WETH, llama a `swap` y después le cobra los USDT.
- **Otros recortes.** Siempre se cambia la mitad del depósito (en el original la proporción es configurable), el swap se cobra a precio justo y no hay comisiones, lista de sanciones ni límites de depósito.

La idea del ataque es la misma que en el original: quien deposita elige un contrato que recibe el control después de que se calcula `nav` y antes de que se lea `totalSupply` y se minteen las participaciones, y desde ahí puede volver a llamar a `deposit`.

| Función | Qué hace |
| --- | --- |
| `getNav()` | Calcula el valor del fondo en USD: saldo de cada token por su precio. |
| `deposit(assets, swapper)` | Guarda el valor actual del fondo en `nav`, cobra `assets` WETH a quien llama y ejecuta `_deposit`. |
| `_deposit(...)` | Cambia la mitad del depósito por USDT, **después** lee `totalSupply`, calcula las participaciones y las mintea. El primer depósito recibe 90; los siguientes, `supply * value / nav`. |
| `_userSwap(...)` | Envía el WETH al `swapper`, le cede el control llamando a `swap` y le cobra los USDT. |
| `exit()` | Quema las participaciones de quien llama y le entrega esa proporción de ambos activos. |

El error está en `shares = supply * value / nav`: la fórmula supone que `supply` y `nav` describen el mismo momento. `nav` se calcula antes de la llamada externa y `supply` se lee después, así que un depósito anidado cambia uno y no el otro.

### 4. Demostración con un test de Foundry

**Test:** [LibertiVaultVulnerable.t.sol](ethereum/test/LibertiVaultVulnerable.t.sol), función `test_Reentrancy_MinteaParticipacionesDeMas`.

#### El ataque en la versión mínima

El atacante es a la vez depositante y `swapper`. Tiene 0,4 WETH y 200 USDT (USD 600), y el fondo parte de 90 participaciones valuadas en USD 1.800.

1. Llama a `deposit` con 0,2 WETH. El vault guarda `nav` = 1.800.
2. Al recibir `swap`, vuelve a llamar a `deposit` con 0,2 WETH. Ese depósito interno calcula `nav` = 1.900 y recibe 90 × 200 / 1.900 ≈ **9,47** participaciones.
3. Sigue el depósito externo: lee `supply` = 99,47 pero usa `nav` = 1.800, así que recibe 99,47 × 200 / 1.800 ≈ **11,05**.
4. Al llamar a `exit` con 20,53 participaciones (en lugar de 20), termina con unos USD 608,57. Los USD 8,57 de ganancia los pierden los inversores que ya estaban en el fondo.

Para comparar, si hiciera los mismos dos depósitos uno después del otro, sin reentrar:

1. Llama a `deposit` con 0,2 WETH. El vault guarda `nav` = 1.800, lee `supply` = 90 y le da 90 × 200 / 1.800 = **10** participaciones. El fondo pasa a valer USD 2.000, con 100 participaciones.
2. Cuando ese depósito termina, vuelve a llamar a `deposit` con 0,2 WETH. El vault guarda `nav` = 2.000, lee `supply` = 100 y le da 100 × 200 / 2.000 = **10** participaciones. El fondo pasa a valer USD 2.200, con 110 participaciones.
3. Al llamar a `exit` con sus 20 participaciones recibe 20/110 del fondo, es decir, 0,2 WETH y 200 USDT. Sumados a los 0,2 WETH que recibió en los swaps, termina con USD 600, lo mismo que tenía. Los inversores que ya estaban en el fondo conservan sus USD 1.800.

### 5. Arreglo, verificación e impacto en el uso y el gas

**Código arreglado:** [LibertiVaultFixed.sol](ethereum/src/LibertiVaultFixed.sol).

#### El arreglo

Agregamos un *lock* (`nonReentrant`) en `deposit` y en `exit`. Es una variable que indica que hay una llamada en curso: al entrar a la función se verifica que esté libre, se toma, se ejecuta el cuerpo y al final se libera. Si mientras tanto alguien vuelve a entrar, el `require` falla y revierte toda la transacción, incluido el depósito externo.

```solidity
bool private locked;

modifier nonReentrant() {
    require(!locked, "reentrancy");
    locked = true;
    _;
    locked = false;
}

function deposit(uint256 assets, ISwapper swapper) external nonReentrant returns (uint256 shares) { ... }
function exit() external nonReentrant { ... }
```

El resto del contrato queda igual. El lock va en las dos funciones porque comparten estado. Si solo protegiéramos `deposit`, un swapper malicioso que ya tenga participaciones podría llamar a `exit` durante el swap de otra persona. En ese momento el vault ya tiene los WETH de su depósito pero todavía no emitió las participaciones nuevas, así que el swapper se lleva parte de ese depósito y quien depositó recibe menos de lo que le corresponde.

#### Impacto en el uso

El lock prohíbe que, mientras el vault le cede el control al swapper, alguien vuelva a llamar a `deposit` o a `exit`. No encontramos un caso legítimo para eso: el swapper solo tiene que recibir WETH y entregar USDT.

Como el lock es global, mientras está tomado bloquea a cualquier llamante, no solo a quien deposita. Pero en Ethereum las transacciones se ejecutan una después de otra, así que el lock solo afecta llamadas anidadas dentro de una misma transacción. Dos usuarios que depositan en transacciones distintas nunca se cruzan.

#### Impacto en el gas

Medido con `forge test --gas-report`. El depósito es el de `test_DepositoNormal`: 0,2 WETH, sin reentrada, en un fondo que ya tiene participaciones.

| | Vulnerable | Arreglado | Diferencia |
| --- | ---: | ---: | ---: |
| Deploy | 879.508 | 960.682 | +81.174 |
| `deposit` | 88.758 | 104.417 | +15.659 (+17,6 %) |

### 6. Resultados de Slither antes y después del arreglo

Corrimos `slither src/LibertiVaultVulnerable.sol` y `slither src/LibertiVaultFixed.sol` desde `tp/ethereum`.

#### Antes del arreglo

```
Detector: arbitrary-send-erc20
LibertiVaultVulnerable._userSwap(ISwapper,uint256) (src/LibertiVaultVulnerable.sol#59-65) uses arbitrary from in transferFrom: require(bool)(usdt.transferFrom(address(swapper),address(this),amountOut)) (src/LibertiVaultVulnerable.sol#63)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation#arbitrary-from-in-transferfrom
INFO:Detectors:
Detector: reentrancy-benign
Reentrancy in LibertiVaultVulnerable._deposit(uint256,ISwapper,uint256) (src/LibertiVaultVulnerable.sol#39-55):
	External calls:
	- returnAmount = _userSwap(swapper,swapAmount) (src/LibertiVaultVulnerable.sol#41)
		- require(bool)(weth.transfer(address(swapper),amountIn)) (src/LibertiVaultVulnerable.sol#61)
		- swapper.swap(amountIn) (src/LibertiVaultVulnerable.sol#62)
		- require(bool)(usdt.transferFrom(address(swapper),address(this),amountOut)) (src/LibertiVaultVulnerable.sol#63)
	State variables written after the call(s):
	- balanceOf[msg.sender] += shares (src/LibertiVaultVulnerable.sol#54)
	- totalSupply += shares (src/LibertiVaultVulnerable.sol#53)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation#reentrancy-vulnerabilities-3
INFO:Slither:src/LibertiVaultVulnerable.sol analyzed (3 contracts with 102 detectors), 2 result(s) found
```

#### Después del arreglo

```
Detector: arbitrary-send-erc20
LibertiVaultFixed._userSwap(ISwapper,uint256) (src/LibertiVaultFixed.sol#63-69) uses arbitrary from in transferFrom: require(bool)(usdt.transferFrom(address(swapper),address(this),amountOut)) (src/LibertiVaultFixed.sol#67)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation#arbitrary-from-in-transferfrom
INFO:Detectors:
Detector: reentrancy-benign
Reentrancy in LibertiVaultFixed._deposit(uint256,ISwapper,uint256) (src/LibertiVaultFixed.sol#45-59):
	External calls:
	- returnAmount = _userSwap(swapper,swapAmount) (src/LibertiVaultFixed.sol#47)
		- require(bool)(weth.transfer(address(swapper),amountIn)) (src/LibertiVaultFixed.sol#65)
		- swapper.swap(amountIn) (src/LibertiVaultFixed.sol#66)
		- require(bool)(usdt.transferFrom(address(swapper),address(this),amountOut)) (src/LibertiVaultFixed.sol#67)
	State variables written after the call(s):
	- balanceOf[msg.sender] += shares (src/LibertiVaultFixed.sol#58)
	- totalSupply += shares (src/LibertiVaultFixed.sol#57)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation#reentrancy-vulnerabilities-3
INFO:Slither:src/LibertiVaultFixed.sol analyzed (3 contracts with 102 detectors), 2 result(s) found
```

#### Lectura

**¿Dispara el mismo detector que en el taller?** No. Sobre `VaultVulnerable`, en la Clase 7, disparó `reentrancy-eth` (severidad alta). Acá sale `reentrancy-benign` (severidad baja): Slither encuentra la reentrada, pero la clasifica como inofensiva.

**¿Por qué la clasifica como benigna?** Slither considera peligrosa una reentrancy cuando una variable de storage del contrato se lee antes de la llamada externa y se escribe después, porque una llamada anidada vería el valor viejo. En nuestro caso el valor que queda desactualizado es `nav`, que no es una variable de storage: sale de `getNav()`, es decir, de los saldos que guardan los contratos de WETH y USDT. Slither ve que `totalSupply` y `balanceOf` se escriben después de la llamada, pero no puede ver que `nav` y `supply` quedan desfasados, porque solo sigue el storage del propio contrato. Ve el síntoma (escrituras después de una llamada externa), no el problema (dos valores que se usan juntos pero se leen en momentos distintos).

**¿Ve la variante no clásica?** No. Si confiáramos en la severidad que asigna, la descartaríamos.

**¿Cambia algo con el arreglo?** No. Antes y después la salida tiene los mismos dos hallazgos, en las mismas funciones. `reentrancy-benign` se sigue reportando aunque `deposit` tenga el lock, porque el hallazgo está en `_deposit`, que es `private` y no lleva el modifier: Slither no tiene en cuenta el `nonReentrant` de la función que la llama. Con esta salida no se puede distinguir la versión vulnerable de la arreglada.

**`arbitrary-send-erc20` (severidad alta) es ruido.** Marca que el `from` del `transferFrom` es `swapper`, una dirección que elige quien llama. Es un patrón que muchas veces permite robar tokens de cualquiera que le haya dado `approve` al contrato. En nuestro ejemplo el vault solo cobra el USDT que corresponde al WETH que acaba de entregar, a precio fijo, así que no hay nada que robar. La herramienta le asigna la severidad más alta a lo irrelevante y la más baja al bug real.

### 7. ¿Tiene un análogo en Cardano?

En el modelo de Cardano, cada validador comprueba por su propia cuenta una transacción cuyos inputs y outputs ya están definidos. Si la transacción es válida, el ledger consume los inputs y crea los nuevos outputs. Como los validadores no se pueden llamar entre sí durante la ejecución, no puede ocurrir ninguna cadena de llamadas.

## Cardano · C4 — Minting policy que no valida el token name ni la cantidad

### 1. ¿Qué es la vulnerabilidad?
El modelo de Cardano permite acuñar tokens de forma nativa. Esto quiere decir que es posible, mediante el desarrollo de políticas, generar y utilizar activos que no son la criptomoneda de la blockchain en sí. Las políticas determinan de qué forma se pueden acuñar y gastar estos activos, también denominados tokens. Si bien las políticas permiten definir múltiples requerimientos, comúnmente se utilizan para determinar quién tiene permiso para acuñar tokens y cuántos. 
Gracias a la flexibilidad que provee el modelo de Cardano para definir estas politicas, es posible darle una variedad de usos distintos a los tokens. Sin embargo, es esta misma flexibilidad la que hace a las políticas particularmente susceptibles a errores por parte del programador. Existen patrones de vulnerabilidades que se observan más frecuentemente que otros. Entre ellos, la falta de validación de distintos parámetros. Un token quedá determinado, no sólo por su ID de política (policy ID), sino que también por su nombre. Es decir que, pueden exisitir dos tokens cuyo policy ID sea idéntico, pero difieran, a causa de llamarse de modo distinto. 
Validar únicamente el policy ID de un token es una vulnerabilidad común, que surge de asumir que esta determina unívocamente al token. No validar el nombre de un token a la hora de mintearlo,  puede resultar en el uso de activos que no se corresponden con los que el programador tenía en mente a la hora de programar el validador. 
Otra particularidad del modelo es que no existe una funcion nativa de burn o gasto de tokens. Se utiliza únicamente "mint". Para acuñar se le asignan parámetros positivos, y para quemar, negativos. Un error, como lo puede ser una inversion de signos, a la hora de verificar la opción que el usuario seleccionó, podria resultar en la quema de tokens cuando se quiere acuñarlos o viceversa.

### 2. ¿Por qué es posible en el modelo de ejecución de Cardano?
A diferencia del modelo de Ethereum, las vulnerabilidades no provienen de un estado mutable compartido, porque no lo hay, sino que de lo que el validador no verifique correctamente. 
La responsabilidad de un validador es asegurarse que transacciones que él no construye, cumplan con una serie de requisitos establecidos, para que se la considere correcta. Todo lo que no se valide explícitamente, se considera aceptable. La omisión de alguna verificación puede resultar entonces en transacciones aprobadas, que según la intención de los programadores, no deberían serlo.

### 3. Ejemplo mínimo en Aiken

```aiken
pub type Accion {
  Acunar
  Quemar
}

validator token_unico_fragil(seed: OutputReference, token_name: ByteArray) {
  mint(accion: Accion, policy_id: PolicyId, tx: Transaction) {
    let cantidad = assets.quantity_of(tx.mint, policy_id, token_name) // BUG 2: No verifica que el token name coincida con lo especificado en tx.mint.
    when accion is {
      Acunar -> {
        let gasta_seed =
          list.any(tx.inputs, fn(i) { i.output_reference == seed })
        gasta_seed && cantidad >= 1 // BUG 1: deja acuñar cualquier cantidad
      }
      Quemar -> cantidad != 0 // BUG 3: no distingue quemar (< 0) de acuñar (> 0)
    }
  }

  else(_) {
    fail
  }
}
```

Es una versión resumida de token_fragil.ak (cardano/validators/token_fragil.ak). La política debería emitir un único token `token_name`, una sola vez, como sucede en el caso de los NFTs. Para eso recibe dos parámetros: `seed`, un UTXO que hay que gastar para acuñar (como un UTXO se gasta una sola vez, el acuñado también ocurre una sola vez), y `token_name`, el nombre del token. El redeemer (`Acunar` o `Quemar`) lo elige quien arma la transacción, y determina que acción se llevara a cabo con el token.

Si bien existen algunos chequeos en el validador, son incompletos y dan lugar a vulnerabilidades:

- Cantidad: al acuñar exige `cantidad >= 1` en vez de `== 1`, así que con la semilla se pueden acuñar 1000 copias del token "único".
- Nombre: `quantity_of` mira solo la entrada de `token_name`. Cualquier otro nombre bajo la misma policy  se acuña sin control.
- Signo: al quemar exige `cantidad != 0` en vez de `< 0`. Con el redeemer `Quemar` se pueden acuñar tokens sin gastar la semilla, en cualquier transacción futura.                         


### 4. Demostración con un test de Aiken

Los tests sobre transacciones en Aiken pueden pensarse como la definición de propiedades que deben cumplirse para cualquier transacción. Es decir: "Si se tiene una transacción que cumple X, debe suceder Y". A diferencia de un test unitario, que funcionaría predicando sobre una transacción en particular: "Para esta transacción, debe suceder Y". 
Con esto en mente, una propiedad que es esperable que cumpla la función de minting de un token es puede ser que solo se pueda mintear una cantidad limitada, o definida de tokens. Por lo cual sería posible para un usuario mintear un número arbitrario de tokens. En el caso del ejemplo propuesto en el inciso 3, se busca que el token se pueda mintear una única vez (cómo es el caso de los NFTs). Un test que verifique estaa propiedad tendría la siguiente forma:

```aiken
// Generador: una tx que gasta la semilla y acuña `q` unidades de un token AUTH,
// con `q` arbitrario (distinto de 0).
pub fn tx_cantidad_arbitraria() -> Fuzzer<Transaction> {
  cantidad()
    |> fuzz.such_that(fn(q) { q != 0 })
    |> fuzz.map(fn(q) { tx_con([input_semilla()], mint_de([(nft_name, q)])) })
}

// Propiedad: si la policy aprueba el acuñado, se acuña exactamente 1 AUTH.
test prop_acunar_solo_cantidad_uno(tx via tx_cantidad_arbitraria()) {
  !politica(Acunar, tx) || assets.quantity_of(tx.mint, policy_id, nft_name) == 1
}
```

El generador está en fixtures.ak (cardano/lib/tp/fixtures.ak) y el test en token_fragil.ak (cardano/validators/token_fragil.ak). Aiken genera transacciones al azar con ese generador y comprueba la propiedad para cada una. Contra la política vulnerable la propiedad falla: el fuzzer encuentra un contraejemplo y lo achica hasta el más simple, una transacción que gasta la semilla y acuña `{AUTH: 2}`. La política la aprueba porque 2 >= 1.


### 5. Arreglo, verificación e impacto en el uso y las ExUnits
El ejemplo propuesto tiene 3 bugs identificados. El arreglo consiste entonces, en agregar o modificar 3 chequeos para que su comportamiento refleje lo que se espera del mismo. El código arreglado se encuentra en token_fixed.ak (cardano/validators/token_fixed.ak).

#### Arreglo

```aiken
validator token_unico_fixed(seed: OutputReference, token_name: ByteArray) {
  mint(accion: Accion, policy_id: PolicyId, tx: Transaction) {
    // FIX 2: todo lo que se acuña o quema bajo esta policy, no sólo `token_name`
    let tokens = assets.tokens(tx.mint, policy_id) |> dict.to_pairs
    when accion is {
      Acunar -> {
        let gasta_seed =
          list.any(tx.inputs, fn(i) { i.output_reference == seed })
        // FIX 1 y 2: un único nombre, el esperado, con cantidad exactamente 1
        when tokens is {
          [Pair(nombre, cantidad)] ->
            gasta_seed && nombre == token_name && cantidad == 1
          _ -> False
        }
      }
      // FIX 3: quemar es cantidad negativa, para todos los nombres
      Quemar -> list.all(tokens, fn(Pair(_, q)) { q < 0 })
    }
  }

  else(_) {
    fail
  }
}
```

El cambio principal es dejar de usar `quantity_of`, que devuelve la cantidad de un nombre, y pasar a usar `assets.tokens`, que devuelve todo*lo que la transacción acuña o quema bajo esta policy, como una lista de pares (nombre, cantidad). De esta manera, lo que la policy no dice explícitamente no pasa:

- Cantidad (bug 1): se exige `cantidad == 1` en lugar de `>= 1`.
- Nombre (bug 2): al acuñar, la lista tiene que tener **un solo** par, y su nombre tiene que ser `token_name`. Cualquier otro nombre hace que la lista tenga más de un elemento y la policy rechaza.
- Signo (bug 3): al quemar, todas las cantidades bajo la policy tienen que ser negativas.

#### Verificación

Los tests de la versión arreglada usan las mismas transacciones que los de la vulnerable (están en fixtures.ak), y el resultado se da vuelta:

| Transacción | `token_fragil` | `token_fixed` |
| --- | --- | --- |
| Con la semilla, `{AUTH: 1000}` | aprueba | rechaza |
| Con la semilla, `{AUTH: 1, ADMIN: 1}` | aprueba | rechaza |
| Sin la semilla, `Quemar`, `{AUTH: 5}` | aprueba | rechaza |
| Sin la semilla, `Quemar`, `{AUTH: -1, ADMIN: 1}` | aprueba | rechaza |
| Con la semilla, `{AUTH: 1}` (uso legítimo) | aprueba | aprueba |
| Sin la semilla, `Quemar`, `{AUTH: -1}` (uso legítimo) | aprueba | aprueba |

Esto sucede para la propiedad del inciso 4, `prop_acunar_solo_cantidad_uno`, apuntada a la versión arreglada pasa los 100 casos (sin `fail once`). Pero también sucede lo mismo para las otras propiedades.

#### Impacto en el uso

El arreglo prohíbe dos cosas que en otros protocolos pueden ser legítimas:

- Acuñar varios nombres en una misma transacción bajo esta policy, o acuñar una colección entera de una vez. Para eso habría que escribir otra policy, que liste explícitamente los nombres permitidos y la cantidad de cada uno.
- Quemar y acuñar en la misma transacción, por ejemplo para canjear un token viejo por uno nuevo.

Para el caso de este ejemplo, un token único que se emite una sola vez, ninguna de las dos cosas hace falta

#### Impacto en las ExUnits

Con `aiken check` es posible medir las ExUnits de cada test y con `aiken build` el tamaño del script compilado en `plutus.json`:

| | Vulnerable | Arreglado | Diferencia |
| --- | ---: | ---: | ---: |
| Tamaño del script | 393 bytes | 407 bytes | +14 |
| Acuñar 1 `AUTH` (mem) | 52.765 | 51.427 | −1.338 (−2,5 %) |
| Acuñar 1 `AUTH` (cpu) | 16.387.929 | 16.281.960 | −105.969 (−0,6 %) |
| Quemar 1 `AUTH` (mem) | 47.775 | 45.871 | −1.904 (−4,0 %) |
| Quemar 1 `AUTH` (cpu) | 13.546.785 | 13.077.655 | −469.130 (−3,5 %) |

Las ExUnits son las de los tests `legit_acunar_el_nft_pasa` y `legit_quemar_el_nft_pasa`, e incluyen la construcción de la transacción dentro del test. Como las transacciones son idénticas en los dos módulos, la diferencia se debe obligatoriamente a la policy.

El costo es prácticamente el mismo. Al acuñar, la versión arreglada hasta sale un poco más barata: comparar contra una lista de un solo elemento cuesta menos que buscar un nombre con `quantity_of`. Al quemar pasa lo mismo: con un solo nombre, recorrer la lista con `list.all` cuesta menos que buscarlo con `quantity_of`. El único costo medible es el tamaño del script, 14 bytes más. 

### 6. Resultados de las herramientas antes y después del arreglo
En Cardano las herramientas con las que contamos para detectar errores y vulnerabilidades son: el compilador en sí mismo, el checklist de la Clase 8 y los property tests.

- El compilador: no da ningún warning sobre `token_fragil.ak`. El código estábien tipado y hace exactamente lo que dice. El bug es que dice lo incorrecto.
- El checklist de la Clase 8: está pensado para validators de *spend* (outputs, double satisfaction, datum, tiempo, firmas). No tiene ítems sobre el campo mint, así que no la detecta.
- Property tests sobre el campo `mint`: la detectan, con una condición importante. Hay que escribir la especificación. La herramienta no sabe que el token tenía que ser único, esa es nuestra intención. Sólo encuentra la diferencia entre lo que especificamos que se requería y lo que hace la policy.


### 7. ¿Tiene un análogo en Ethereum?
Sí, aunque de otra forma. En Ethereum la funcionalidad necesario para implementar tokens no está desarrollada como en Cardano, sino que un token se implementa directament como ub contrato con estado:

- Cantidad: el contrato ERC-20 / ERC-721 guarda `totalSupply` y los `balances` en su storage. Para NFTs, la unicidad se chequea directo (`require(totalSupply == 0)`). El análogo del bug es un `mint` sin tope o sin control de acceso: cualquiera llama `mint(to, 1000)`.
- Token name: el análogo es ERC-1155 (un contrato, muchos `id`). Un `mint(id, amount)` que no valida el `id` emite tipos de token que no deberían existir. 
- Signo: prácticamente desaparece. Acuñar y quemar son funciones distintas (`_mint` y `_burn`), y las cantidades son `uint256`, que no puede ser negativo. El atacante no elige la opción con un dato elige qué función llamar, y cada una tiene su `require`. 

La diferencia de fondo: en Ethereum la lógica ejecuta el cambio (el contrato
escribe el balance). En Cardano la policy sólo valida*un cambio que propone la tx, y lo que
no valida queda permitido.