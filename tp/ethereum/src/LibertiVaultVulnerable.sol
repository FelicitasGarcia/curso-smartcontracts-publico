// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "./Interfaces.sol";

contract LibertiVaultVulnerable {
    uint256 public constant WETH_PRICE = 1000; // Expresado en USD, asumiendo precio constante para simplificar
    uint256 public constant USDT_PRICE = 1; // Expresado en USD, asumiendo precio constante para simplificar
    uint256 public constant INITIAL_SHARES = 90 ether;

    IToken public immutable weth;
    IToken public immutable usdt;

    uint256 public totalSupply; // Cantidad total de participaciones
    mapping(address => uint256) public balanceOf;

    constructor(IToken _weth, IToken _usdt) {
        weth = _weth;
        usdt = _usdt;
    }

    // Calcula el valor del fondo en USD: saldo de cada token por su precio.
    function getNav() public view returns (uint256) {
        return weth.balanceOf(address(this)) * WETH_PRICE + usdt.balanceOf(address(this)) * USDT_PRICE;
    }

    // Guarda el valor actual del fondo en nav, cobra assets WETH a quien llama y ejecuta _deposit.
    function deposit(uint256 assets, ISwapper swapper) external returns (uint256 shares) {
        uint256 nav = getNav(); // Checks
        require(weth.transferFrom(msg.sender, address(this), assets));
        shares = _deposit(assets, swapper, nav);
    }

    // Cambia la mitad del deposito por USDT, despues lee totalSupply, calcula las participaciones y las mintea.
    // El primer deposito recibe 90; los siguientes, supply * value / nav.
    function _deposit(uint256 assets, ISwapper swapper, uint256 nav) private returns (uint256 shares) {
        uint256 swapAmount = assets / 2;
        uint256 returnAmount = _userSwap(swapper, swapAmount); // Interaction

        uint256 supply = totalSupply; // Effects
        if (supply == 0) {
            shares = INITIAL_SHARES;
        } else {
            uint256 value = (assets - swapAmount) * WETH_PRICE + returnAmount * USDT_PRICE;
            // Por hacer la interaccion antes del efecto, supply puede ser nuevo y nav viejo,
            // haciendo que el atacante reciba mas participaciones de las que le corresponden.
            shares = supply * value / nav;
        }

        totalSupply += shares; // Effects
        balanceOf[msg.sender] += shares;
    }

    // Envia el WETH al swapper, le cede el control llamando a swap y le cobra los USDT.
    // Funcion propia que armamos para el ejemplo
    function _userSwap(ISwapper swapper, uint256 amountIn) private returns (uint256) {
        uint256 amountOut = amountIn * WETH_PRICE / USDT_PRICE; // Convierte el WETH en USDT usando el rate fijo
        require(weth.transfer(address(swapper), amountIn));
        swapper.swap(amountIn); // Interaction
        require(usdt.transferFrom(address(swapper), address(this), amountOut));
        return amountOut;
    }

    // Quema las participaciones de quien llama y le entrega esa proporcion de ambos activos.
    function exit() external {
        uint256 shares = balanceOf[msg.sender];
        uint256 supply = totalSupply;
        balanceOf[msg.sender] = 0;
        totalSupply = supply - shares;
        require(weth.transfer(msg.sender, weth.balanceOf(address(this)) * shares / supply));
        require(usdt.transfer(msg.sender, usdt.balanceOf(address(this)) * shares / supply));
    }
}
