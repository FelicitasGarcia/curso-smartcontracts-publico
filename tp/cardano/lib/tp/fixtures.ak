//// Helpers de test compartidos por token_fragil.ak y token_fixed.ak, para que
//// las dos policies se prueben con exactamente las mismas transacciones.

use aiken/collection/dict
use aiken/collection/list
use aiken/fuzz
use cardano/address.{from_verification_key}
use cardano/assets.{PolicyId, Value}
use cardano/transaction.{
  Input, NoDatum, Output, OutputReference, Transaction, placeholder,
}

/// El hash de la policy (en la cadena es el hash del script; acá es inventado).
pub const policy_id: PolicyId =
  #"00000000000000000000000000000000000000000000000000c0ffee"

/// El único token que la policy debería emitir.
pub const nft_name: ByteArray = "AUTH"

/// Un token que la policy no debería emitir nunca.
pub const otro_name: ByteArray = "ADMIN"

/// El UTXO semilla: gastarlo es lo que hace al token único.
pub const semilla: OutputReference =
  OutputReference { transaction_id: #"5eed", output_index: 0 }

fn input_en(ref: OutputReference) -> Input {
  Input {
    output_reference: ref,
    output: Output {
      address: from_verification_key(#"a11ce0"),
      value: assets.from_lovelace(5_000_000),
      datum: NoDatum,
      reference_script: None,
    },
  }
}

/// El input que gasta la semilla.
pub fn input_semilla() -> Input {
  input_en(semilla)
}

/// Un input cualquiera, que no es la semilla.
pub fn input_cualquiera() -> Input {
  input_en(OutputReference { transaction_id: #"01", output_index: 7 })
}

/// El campo `mint` a partir de pares (nombre, cantidad) bajo nuestra policy.
pub fn mint_de(entradas: List<(ByteArray, Int)>) -> Value {
  list.foldl(
    entradas,
    assets.zero,
    fn((n, q), acc) { assets.add(acc, policy_id, n, q) },
  )
}

/// Una tx con los inputs y el campo `mint` dados.
pub fn tx_con(inputs: List<Input>, mint: Value) -> Transaction {
  Transaction { ..placeholder, inputs, mint }
}

// ---------------------------------------------------------------------------
// Generadores para los property tests (uno por bug)
// ---------------------------------------------------------------------------

/// Una cantidad: chica (cerca del 0, donde están los bordes) o arbitraria.
pub fn cantidad() -> Fuzzer<Int> {
  fuzz.either(fuzz.int_between(-3, 3), fuzz.int())
}

/// Un nombre distinto de `nft_name`.
fn otro_nombre() -> Fuzzer<ByteArray> {
  fuzz.either(fuzz.constant(otro_name), fuzz.bytearray_between(0, 4))
    |> fuzz.such_that(fn(n) { n != nft_name })
}

/// Bug 1: gasta la semilla y acuña `q` AUTH, con `q` arbitrario (≠ 0).
pub fn tx_cantidad_arbitraria() -> Fuzzer<Transaction> {
  cantidad()
    |> fuzz.such_that(fn(q) { q != 0 })
    |> fuzz.map(fn(q) { tx_con([input_semilla()], mint_de([(nft_name, q)])) })
}

/// Bug 2: gasta la semilla y acuña 1 AUTH, más al menos otro nombre.
pub fn tx_con_otros_nombres() -> Fuzzer<Transaction> {
  fuzz.list_between(fuzz.tuple(otro_nombre(), cantidad()), 1, 3)
    |> fuzz.map(fn(es) { mint_de([(nft_name, 1), ..es]) })
    // descarta los casos en que los otros nombres se cancelan entre sí
    |> fuzz.such_that(fn(m) { dict.size(assets.tokens(m, policy_id)) > 1 })
    |> fuzz.map(fn(m) { tx_con([input_semilla()], m) })
}

/// Bug 3: no gasta la semilla; acuña o quema cantidades arbitrarias de AUTH
/// y de otros nombres (para usar con `Quemar`).
pub fn tx_mint_arbitrario_sin_semilla() -> Fuzzer<Transaction> {
  let nombre = fuzz.either(fuzz.constant(nft_name), otro_nombre())
  fuzz.list_between(fuzz.tuple(nombre, cantidad()), 1, 4)
    |> fuzz.map(mint_de)
    |> fuzz.such_that(fn(m) { m != assets.zero })
    |> fuzz.map(fn(m) { tx_con([input_cualquiera()], m) })
}
