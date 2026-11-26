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

### 2. ¿Por qué es posible en el modelo de ejecución de Cardano?

### 3. Ejemplo mínimo en Aiken

### 4. Demostración con un test de Aiken

### 5. Arreglo, verificación e impacto en el uso y las ExUnits

### 6. Resultados de las herramientas antes y después del arreglo

### 7. ¿Tiene un análogo en Ethereum?
