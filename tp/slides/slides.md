---
marp: true
theme: default
paginate: true
header: 'Trabajo final — Explicá una vulnerabilidad'
footer: 'E6 Reentrancy · C4 Minting policy'
style: |
  section { font-size: 24px; }
  section.lead { justify-content: center; text-align: center; }
  section.lead h1 { font-size: 46px; }
  section.lead h2 { font-size: 28px; color: #475569; }
  section.sep { justify-content: center; background: #243F50; color: #fff; }
  section.sep h1 { color: #fff; font-size: 48px; }
  section.sep p { color: #cbd7de; }
  h2 { color: #243F50; }
  table { font-size: 19px; }
  th { background: #f1f5f9; }
  svg { display: block; margin: 0.3em auto; }
  pre { font-size: 15px; }
  .key { background: #fef9c3; border-left: 6px solid #ca8a04; padding: 0.3em 0.7em; }
  .demo { background: #dcfce7; border-left: 6px solid #16a34a; padding: 0.3em 0.7em; }
  .chico { font-size: 19px; color: #54636D; }
  .cols { display: grid; grid-template-columns: 1fr 1fr; gap: 1em; }
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _header: '' -->
<!-- _footer: '' -->

# Explicá una vulnerabilidad

## Ethereum E6: Reentrancy (caso Libertify)
## Cardano C4: Minting policy que no valida token name ni cantidad

Matías Eliel Waisman · Felicitas Garcia

---

<!-- _class: sep -->

# Ethereum · E6
# Reentrancy

Caso real: Libertify (2023)

---

## ¿Qué es?

Un contrato **llama a otro contrato antes de actualizar su propio estado**.
El llamado aprovecha y **vuelve a entrar** a la función, que todavía ve el estado viejo.

- La operación se repite más veces de las previstas.
- The DAO (2016): el atacante repitió retiros antes de que se actualizara su saldo.

<div class="key">

**Por qué en Ethereum:** las llamadas entre contratos son **síncronas**. Al llamar, el
contrato **cede el control** hasta que la llamada vuelve, y en el medio lo pueden volver a
llamar dentro de la misma transacción.

</div>

---

## El caso real: el vault de Libertify

Un vault que recibe WETH, cambia una parte por USDT y te da **participaciones**:

```
shares = supply * value / nav
```

- `supply`: participaciones que ya existen · `nav`: valor del fondo · `value`: lo que aportás
- Para el swap, `deposit` llama al router de 1inch con un calldata **que arma quien deposita**,
  incluido el contrato que ejecuta el swap.
- El atacante pone ahí **un contrato propio** que vuelve a llamar a `deposit`.

<div class="key">

La fórmula supone que `supply` y `nav` son **del mismo momento**. Con la reentrada, no lo son.

</div>

---

## Nuestra versión mínima — `LibertiVaultVulnerable.sol`

```solidity
function deposit(uint256 assets, ISwapper swapper) external returns (uint256 shares) {
    uint256 nav = getNav();                          // nav: ANTES de la llamada
    require(weth.transferFrom(msg.sender, address(this), assets));
    shares = _deposit(assets, swapper, nav);
}

function _deposit(uint256 assets, ISwapper swapper, uint256 nav) private returns (uint256 shares) {
    uint256 returnAmount = _userSwap(swapper, assets / 2);   // cede el control
    uint256 supply = totalSupply;                    // supply: DESPUÉS de la llamada
    ...
    shares = supply * value / nav;                   // mezcla supply nuevo con nav viejo
    totalSupply += shares;
    balanceOf[msg.sender] += shares;
}
```

<span class="chico">Simplificaciones: precios fijos (1 WETH = USD 1.000), un `ISwapper` en lugar del calldata de 1inch, siempre se cambia la mitad del depósito.</span>

---

## El ataque, con números

<svg viewBox="0 0 900 270" width="760">
  <g font-family="sans-serif" font-size="15">
    <rect x="40" y="10" width="220" height="40" rx="6" fill="#243F50"/>
    <text x="150" y="36" fill="#fff" text-anchor="middle" font-weight="bold">Vault</text>
    <rect x="620" y="10" width="240" height="40" rx="6" fill="#243F50"/>
    <text x="740" y="36" fill="#fff" text-anchor="middle" font-weight="bold">Atacante (swapper)</text>
    <line x1="150" y1="50" x2="150" y2="290" stroke="#94a3b8" stroke-dasharray="5,4"/>
    <line x1="740" y1="50" x2="740" y2="290" stroke="#94a3b8" stroke-dasharray="5,4"/>
    <line x1="735" y1="80" x2="160" y2="80" stroke="#243F50" stroke-width="2" marker-end="url(#f)"/>
    <text x="445" y="72" text-anchor="middle">1. deposit(0,2 WETH) → guarda nav = 1.800</text>
    <line x1="155" y1="120" x2="730" y2="120" stroke="#243F50" stroke-width="2" marker-end="url(#f)"/>
    <text x="445" y="112" text-anchor="middle">swap() — el vault cede el control</text>
    <line x1="735" y1="160" x2="160" y2="160" stroke="#b91c1c" stroke-width="2.5" marker-end="url(#g)"/>
    <text x="445" y="152" text-anchor="middle" fill="#b91c1c" font-weight="bold">2. deposit(0,2 WETH) otra vez — reentrada</text>
    <text x="445" y="185" text-anchor="middle" font-size="14">interno: nav = 1.900, supply = 90 → 9,47 participaciones</text>
    <line x1="160" y1="220" x2="730" y2="220" stroke="#243F50" stroke-dasharray="6,4" marker-end="url(#f)"/>
    <text x="445" y="212" text-anchor="middle">vuelve el swap externo</text>
    <text x="445" y="250" text-anchor="middle" font-size="14" fill="#b91c1c">3. externo: supply = 99,47 (nuevo) pero nav = 1.800 (viejo) → 11,05 participaciones</text>
    <defs>
      <marker id="f" markerWidth="10" markerHeight="10" refX="9" refY="5" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#243F50"/></marker>
      <marker id="g" markerWidth="10" markerHeight="10" refX="9" refY="5" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#b91c1c"/></marker>
    </defs>
  </g>
</svg>

| | Participaciones | Al salir del fondo |
|---|---:|---:|
| Dos depósitos **con** reentrada | 20,53 | **USD 608,57** |
| Los mismos dos depósitos, uno después del otro | 20 | USD 600 |

Los USD 8,57 los pierden los inversores que ya estaban en el fondo.

---

## El test que lo demuestra (Foundry)

```solidity
function swap(uint256) external {           // el contrato del atacante
    require(msg.sender == address(vault));
    if (!reentered) {
        reentered = true;
        vault.deposit(amount, this);          // ¡reentrada!
    }
}
```

`test_Reentrancy_MinteaParticipacionesDeMas`: el atacante arranca con USD 600 y termina
con **USD 608,57** (`assertApproxEqAbs`).

<div class="demo">

**Demo:** `cd tp/ethereum && forge test --match-contract LibertiVaultVulnerable -vv`

</div>

---

## El arreglo: un lock `nonReentrant`

```solidity
modifier nonReentrant() {
    require(!locked, "reentrancy");
    locked = true;
    _;
    locked = false;
}
function deposit(...) external nonReentrant ...
function exit() external nonReentrant ...
```

- En **las dos** funciones: si no, un swapper podría llamar a `exit` en medio del depósito de otro.
- El test se da vuelta (`test_Reentrancy_Revierte`). **Uso:** no hay un caso legítimo de reentrar.

| Gas | Vulnerable | Arreglado | Diferencia |
|---|---:|---:|---:|
| Deploy | 879.520 | 960.670 | +9,2 % |
| `deposit` | 88.758 | 104.417 | **+17,6 %** |

---

## ¿Lo detecta Slither?

Misma salida **antes y después** del arreglo:

| Detector | Severidad | ¿Qué es? |
|---|---|---|
| `reentrancy-benign` en `_deposit` | **baja** | el bug real, clasificado como inofensivo |
| `arbitrary-send-erc20` en `_userSwap` | **alta** | ruido: no hay nada que robar |

- En el taller (Clase 7) disparaba `reentrancy-eth` (alta). Acá no: el valor desactualizado,
  `nav`, **no es storage** del vault. Ve el síntoma, no el problema.
- No tiene en cuenta el `nonReentrant` de quien llama a `_deposit`: no distingue el fix.

<div class="key">

La herramienta le da la severidad más alta a lo irrelevante y la más baja al bug real.

</div>

---

## ¿Tiene análogo en Cardano?

**No.** En EUTXO cada validador comprueba, por su cuenta, una transacción cuyos inputs y
outputs **ya están definidos**.

- Los validadores no se llaman entre sí: no hay cadena de llamadas.
- No hay "ceder el control" en medio de la ejecución.
- No hay estado compartido que se lea en un momento y se escriba en otro.

---

<!-- _class: sep -->

# Cardano · C4
# Minting policy que no valida el token name ni la cantidad

---

## ¿Qué es?

En Cardano los tokens son **nativos**. Cada familia de tokens tiene una **minting
policy**: un programa que decide si una transacción puede acuñarlos o quemarlos.

- Un token es **(policy ID, nombre)**: una misma policy puede emitir `AUTH`, `ADMIN`, …
- No hay `burn`: todo es `mint`, con cantidad **positiva = acuñar, negativa = quemar**.

Una policy que no revisa **qué** se acuña deja emitir tokens fuera de las reglas:

| Lo que no valida | Qué permite |
|---|---|
| la **cantidad** | 1000 copias del token "único" |
| el **nombre** | otros nombres bajo la misma policy |
| el **signo** | usar el camino de "quemar" para acuñar |

---

## ¿Por qué en EUTXO?

<div class="key">

Un validador es un **predicado sobre una transacción que él no construyó**.
Todo lo que no valida explícitamente, lo permite.

</div>

- No hay estado mutable compartido: el bug no viene de ahí, sino de **lo que no se verifica**.
- La policy corre **una vez** por transacción para todo su policy ID, sin importar cuántos
  nombres haya adentro.
- El redeemer (`Acunar` / `Quemar`) lo elige quien arma la transacción: **no garantiza** lo
  que la transacción hace.

---

## Ejemplo mínimo — `token_fragil.ak`

Debería emitir **un único** `token_name`, **una sola vez** (como un NFT): para acuñar hay
que gastar el UTXO `seed`.

```rust
validator token_unico_fragil(seed: OutputReference, token_name: ByteArray) {
  mint(accion: Accion, policy_id: PolicyId, tx: Transaction) {
    let cantidad = assets.quantity_of(tx.mint, policy_id, token_name) // BUG 2: sólo mira un nombre
    when accion is {
      Acunar -> {
        let gasta_seed = list.any(tx.inputs, fn(i) { i.output_reference == seed })
        gasta_seed && cantidad >= 1 // BUG 1: >= en vez de ==
      }
      Quemar -> cantidad != 0 // BUG 3: no mira el signo
    }
  }
  else(_) { fail }
}
```

---

## Los ataques: transacciones que la policy aprueba

En EUTXO el exploit no es un contrato: es **una transacción armada como dato**.
Cada PoC (forma de la Clase 9) **pasa**, y ese pase es el bug.

| Test | Transacción | Bug |
|---|---|---|
| `poc_acunar_mil_copias_se_aprueba` | con semilla, `{AUTH: 1000}` | cantidad |
| `poc_acunar_otro_token_name_se_aprueba` | con semilla, `{AUTH: 1, ADMIN: 1}` | nombre |
| `poc_acunar_con_redeemer_quemar_se_aprueba` | **sin** semilla, `Quemar`, `{AUTH: 5}` | signo |
| `poc_quemar_uno_y_acunar_otro_se_aprueba` | sin semilla, `Quemar`, `{AUTH: -1, ADMIN: 1}` | signo + nombre |

El bug del signo es el peor: **no hace falta la semilla**, se repite para siempre.

<div class="demo">

**Demo:** `cd tp/cardano && aiken check -m poc_`

</div>

---

## La propiedad: para **toda** transacción

```rust
// tx_cantidad_arbitraria: gasta la semilla y acuña q AUTH, con q != 0 arbitrario
test prop_acunar_solo_cantidad_uno(tx via tx_cantidad_arbitraria()) {
  !politica(Acunar, tx) || assets.quantity_of(tx.mint, policy_id, nft_name) == 1
}
```

Aiken genera transacciones al azar y busca una que rompa la propiedad.

| Propiedad (una por bug) | Contraejemplo contra la vulnerable |
|---|---|
| `prop_acunar_solo_cantidad_uno` | `{AUTH: 2}` (la aprueba porque 2 ≥ 1) |
| `prop_acunar_rechaza_otros_nombres` | `{AUTH: 1, ADMIN: 1}` |
| `prop_quemar_solo_negativos` | `Quemar`, `{AUTH: 1}`, sin semilla |

<span class="chico">En el repo están marcadas `fail once` para que `aiken check` quede en verde. Sin eso, fallan con estos contraejemplos.</span>

---

## El arreglo — `token_fixed.ak`

`quantity_of` (un nombre) → `assets.tokens` (**todo** lo que se acuña o quema bajo la policy).
Lo que la policy no nombra, no pasa.

```rust
let tokens = assets.tokens(tx.mint, policy_id) |> dict.to_pairs     // FIX 2
when accion is {
  Acunar -> {
    let gasta_seed = list.any(tx.inputs, fn(i) { i.output_reference == seed })
    when tokens is {
      [Pair(nombre, cantidad)] ->                                    // FIX 1 y 2
        gasta_seed && nombre == token_name && cantidad == 1
      _ -> False
    }
  }
  Quemar -> list.all(tokens, fn(Pair(_, q)) { q < 0 })               // FIX 3
}
```

Las **mismas** transacciones de los PoCs ahora se rechazan (`fix_*`), el uso legítimo
sigue andando (`legit_*`) y las 3 propiedades pasan los 100 casos.

<div class="demo">

**Demo:** `aiken check` → 20 tests en verde

</div>

---

## ¿Cuánto cuesta el arreglo?

<div class="cols">
<div>

**En ExUnits: casi nada**

| | Vulnerable | Arreglado |
|---|---:|---:|
| Script | 393 B | 407 B |
| Acuñar (mem) | 52.765 | 51.427 |
| Acuñar (cpu) | 16,39 M | 16,28 M |
| Quemar (mem) | 47.775 | 45.871 |
| Quemar (cpu) | 13,55 M | 13,08 M |

<span class="chico">Con un solo nombre, recorrer la lista cuesta menos que `quantity_of`.</span>

</div>
<div>

**En uso: prohíbe dos cosas**

- Acuñar **varios nombres** en una misma transacción (por ejemplo, una colección entera de una vez).
- **Quemar y acuñar** en la misma transacción (por ejemplo, canjear un token viejo por uno nuevo).

Para un token único que se emite una sola vez, ninguna de las dos hace falta.

</div>
</div>

---

## ¿Alguna herramienta lo detecta?

| Herramienta | Resultado |
|---|---|
| **Compilador** (`aiken check`) | **No:** ningún warning. El código hace exactamente lo que dice; el bug es que dice lo incorrecto. |
| **Checklist de la Clase 8** | **No:** está pensado para validators de *spend*. No tiene ítems sobre el campo `mint`. |
| **Property tests** sobre `mint` | **Sí**, con una condición: hay que escribir la especificación. |

<div class="key">

La herramienta no sabe que el token tenía que ser único: **esa es nuestra intención**.
Sólo encuentra la diferencia entre lo que especificamos y lo que hace la policy.

</div>

---

## ¿Tiene análogo en Ethereum?

**Sí, pero toma otra forma:** en Ethereum el token **es** un contrato con estado.

| Bug en Cardano | En Ethereum |
|---|---|
| Cantidad | `mint` sin tope o sin control de acceso: cualquiera llama `mint(to, 1000)`. La unicidad se chequea directo con `totalSupply`. |
| Nombre | ERC-1155 (un contrato, muchos `id`): un `mint(id, amount)` que no valida el `id`. |
| Signo | **Desaparece:** `_mint` y `_burn` son funciones distintas, y `uint256` no puede ser negativo. |

<div class="key">

En Ethereum la lógica **ejecuta** el cambio. En Cardano la policy sólo **valida** un cambio
que propone la transacción, y lo que no valida queda permitido.

</div>

---

<!-- _class: lead -->

# Conclusión

| | Ethereum (E6) | Cardano (C4) |
|---|---|---|
| El bug viene de… | ceder el control **en medio** de la ejecución | lo que el validador **no mira** de la transacción |
| El exploit es… | un contrato que reentra | una transacción armada como dato |
| La herramienta… | lo ve como "benigno" | no lo ve sin una especificación |
| El fix cuesta… | +17,6 % de gas en `deposit` | +14 bytes, usos que prohíbe |

**Cómo se rompe un contrato depende del modelo de ejecución.**
