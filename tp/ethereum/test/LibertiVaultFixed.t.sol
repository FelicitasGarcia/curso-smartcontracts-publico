// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import "../src/LibertiVaultFixed.sol";
import {TokenSimplificado} from "./LibertiVaultVulnerable.t.sol";

contract AtacanteLibertifyFixed is ISwapper {
    LibertiVaultFixed vault;
    uint256 amount;
    bool reentered;

    constructor(LibertiVaultFixed _vault, TokenSimplificado weth, TokenSimplificado usdt) {
        vault = _vault;
        weth.approve(address(_vault), type(uint256).max);
        usdt.approve(address(_vault), type(uint256).max);
    }

    function attack(uint256 _amount) external {
        amount = _amount;
        vault.deposit(_amount, this);
    }

    function swap(uint256) external {
        require(msg.sender == address(vault));
        if (!reentered) {
            reentered = true;
            vault.deposit(amount, this); // Reentrada!!!
        }
    }
}

contract LibertiVaultFixedTest is Test, ISwapper {
    TokenSimplificado weth;
    TokenSimplificado usdt;
    LibertiVaultFixed vault;

    address lp = makeAddr("lp");

    function setUp() public {
        weth = new TokenSimplificado();
        usdt = new TokenSimplificado();
        vault = new LibertiVaultFixed(IToken(address(weth)), IToken(address(usdt)));

        weth.mint(address(vault), 0.9 ether);
        usdt.mint(address(vault), 900 ether);
        deal(address(vault), lp, 90 ether, true); // 90 participaciones para el lp
        // Montos finales como resumen
        assertEq(weth.balanceOf(address(vault)), 0.9 ether);
        assertEq(usdt.balanceOf(address(vault)), 900 ether);
        assertEq(vault.totalSupply(), 90 ether);
    }

    function swap(uint256) external {}

    function test_DepositoNormal() public {
        usdt.mint(address(this), 100 ether);
        usdt.approve(address(vault), 100 ether);
        weth.mint(lp, 0.2 ether);
        vm.startPrank(lp);
        weth.approve(address(vault), 0.2 ether);
        vault.deposit(0.2 ether, this);
        vm.stopPrank();
        assertEq(vault.totalSupply(), 100 ether);
    }

    // Dos depósitos de 0,2 WETH anidados revierten.
    function test_Reentrancy_Revierte() public {
        AtacanteLibertifyFixed attacker = new AtacanteLibertifyFixed(vault, weth, usdt);
        weth.mint(address(attacker), 0.4 ether); // Para los dos depósitos
        usdt.mint(address(attacker), 200 ether); // Para pagar los dos swaps

        vm.expectRevert(bytes("reentrancy"));
        attacker.attack(0.2 ether);

        assertEq(vault.balanceOf(address(attacker)), 0);
        assertEq(vault.totalSupply(), 90 ether);
        assertEq(weth.balanceOf(address(vault)), 0.9 ether);
        assertEq(usdt.balanceOf(address(vault)), 900 ether);
    }
}
