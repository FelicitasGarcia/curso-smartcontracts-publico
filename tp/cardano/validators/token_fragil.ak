//// token_fragil.ak — minting policy de un token único, con los tres bugs de C4.
////
//// Debería emitir UN solo `token_name`, una única vez (hay que gastar `seed`),
//// y dejar quemarlo cuando se quiera. En cambio:
////   1. [cantidad] acuña cualquier cantidad (`>= 1` en vez de `== 1`).
////   2. [nombre]   sólo mira `token_name`: otros nombres pasan sin control.
////   3. [signo]    `Quemar` acepta cantidades positivas: se acuña sin semilla.

use aiken/collection/dict
use aiken/collection/list
use cardano/assets.{PolicyId}
use cardano/transaction.{OutputReference, Transaction}
use tp/fixtures.{
  input_cualquiera, input_semilla, mint_de, nft_name, otro_name, policy_id,
  semilla, tx_cantidad_arbitraria, tx_con, tx_con_otros_nombres,
  tx_mint_arbitrario_sin_semilla,
}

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

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

fn politica(accion: Accion, tx: Transaction) -> Bool {
  token_unico_fragil.mint(semilla, nft_name, accion, policy_id, tx)
}

// Uso legítimo
test legit_acunar_el_nft_pasa() {
  politica(Acunar, tx_con([input_semilla()], mint_de([(nft_name, 1)])))
}

test legit_acunar_sin_la_semilla_falla() {
  !politica(Acunar, tx_con([input_cualquiera()], mint_de([(nft_name, 1)])))
}

test legit_quemar_el_nft_pasa() {
  politica(Quemar, tx_con([input_cualquiera()], mint_de([(nft_name, -1)])))
}

// PoCs (forma de la Clase 9): la policy APRUEBA estas tx y no debería.
// El test pasa, y ese pase es el bug.
test poc_acunar_mil_copias_se_aprueba() {
  politica(Acunar, tx_con([input_semilla()], mint_de([(nft_name, 1000)])))
}

test poc_acunar_otro_token_name_se_aprueba() {
  politica(
    Acunar,
    tx_con([input_semilla()], mint_de([(nft_name, 1), (otro_name, 1)])),
  )
}

test poc_acunar_con_redeemer_quemar_se_aprueba() {
  politica(Quemar, tx_con([input_cualquiera()], mint_de([(nft_name, 5)])))
}

test poc_quemar_uno_y_acunar_otro_se_aprueba() {
  politica(
    Quemar,
    tx_con([input_cualquiera()], mint_de([(nft_name, -1), (otro_name, 1)])),
  )
}

// Propiedades, una por bug. Contra esta policy son falsas: `fail once` hace
// que el test pase si el fuzzer encuentra un contraejemplo. Sacándolo, se ven
// fallar (`aiken check -m prop_`).
test prop_acunar_solo_cantidad_uno(tx via tx_cantidad_arbitraria()) fail once {
  !politica(Acunar, tx) || assets.quantity_of(tx.mint, policy_id, nft_name) == 1
}

test prop_acunar_rechaza_otros_nombres(tx via tx_con_otros_nombres()) fail once {
  !politica(Acunar, tx)
}

test prop_quemar_solo_negativos(
  tx via tx_mint_arbitrario_sin_semilla(),
) fail once {
  !politica(Quemar, tx) || list.all(
    dict.values(assets.tokens(tx.mint, policy_id)),
    fn(q) { q < 0 },
  )
}
