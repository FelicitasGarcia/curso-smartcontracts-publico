//// token_fixed.ak — la policy de token_fragil.ak, arreglada.
////
//// Usa `assets.tokens` (todo lo que se acuña o quema bajo la policy) en vez de
//// `quantity_of` (un solo nombre). Los tests usan las mismas tx que los de
//// token_fragil.ak, y el resultado se da vuelta.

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

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

fn politica(accion: Accion, tx: Transaction) -> Bool {
  token_unico_fixed.mint(semilla, nft_name, accion, policy_id, tx)
}

// Uso legítimo: sigue funcionando
test legit_acunar_el_nft_pasa() {
  politica(Acunar, tx_con([input_semilla()], mint_de([(nft_name, 1)])))
}

test legit_acunar_sin_la_semilla_falla() {
  !politica(Acunar, tx_con([input_cualquiera()], mint_de([(nft_name, 1)])))
}

test legit_quemar_el_nft_pasa() {
  politica(Quemar, tx_con([input_cualquiera()], mint_de([(nft_name, -1)])))
}

// Las tx de los PoCs de token_fragil.ak: ahora se RECHAZAN.
test fix_acunar_mil_copias_se_rechaza() {
  !politica(Acunar, tx_con([input_semilla()], mint_de([(nft_name, 1000)])))
}

test fix_acunar_otro_token_name_se_rechaza() {
  !politica(
    Acunar,
    tx_con([input_semilla()], mint_de([(nft_name, 1), (otro_name, 1)])),
  )
}

test fix_acunar_con_redeemer_quemar_se_rechaza() {
  !politica(Quemar, tx_con([input_cualquiera()], mint_de([(nft_name, 5)])))
}

test fix_quemar_uno_y_acunar_otro_se_rechaza() {
  !politica(
    Quemar,
    tx_con([input_cualquiera()], mint_de([(nft_name, -1), (otro_name, 1)])),
  )
}

// Las mismas propiedades, sin `fail once`: pasan los 100 casos.
test prop_acunar_solo_cantidad_uno(tx via tx_cantidad_arbitraria()) {
  !politica(Acunar, tx) || assets.quantity_of(tx.mint, policy_id, nft_name) == 1
}

test prop_acunar_rechaza_otros_nombres(tx via tx_con_otros_nombres()) {
  !politica(Acunar, tx)
}

test prop_quemar_solo_negativos(tx via tx_mint_arbitrario_sin_semilla()) {
  !politica(Quemar, tx) || list.all(
    dict.values(assets.tokens(tx.mint, policy_id)),
    fn(q) { q < 0 },
  )
}
