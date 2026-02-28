#!/bin/bash
# Script de compilación para ModelSim
# Uso: ./compile_modelsim.sh
# O manualmente en ModelSim: do compile_modelsim.do

echo "=========================================="
echo "Compilación para ModelSim - VVVF CycloFlex"
echo "=========================================="

# Crear directorio de trabajo
if [ ! -d "work" ]; then
    echo "Creando directorio 'work'..."
    mkdir work
fi

# Limpiar simulaciones anteriores
echo "Limpiando simulaciones anteriores..."
rm -rf work/*

# Compilar librerías IEEE
echo "Compilando librerías IEEE (si es necesario)..."

# Compilar archivos en orden correcto
echo ""
echo "Compilando archivos VHDL..."
echo "1/4 Compilando vvvf_inverter_pkg.vhdl..."
vcom -93 vvvf_inverter_pkg.vhdl

echo "2/4 Compilando vvvf_inverter.vhdl..."
vcom -93 vvvf_inverter.vhdl

echo "3/4 Compilando vvvf_cycloflex_top.vhdl..."
vcom -93 vvvf_cycloflex_top.vhdl

echo "4/4 Compilando vvvf_cycloflex_tb.vhdl..."
vcom -93 vvvf_cycloflex_tb.vhdl

echo ""
echo "=========================================="
echo "✓ Compilación completada"
echo "=========================================="
echo ""
echo "Para simular, ejecuta:"
echo "  vsim -t 1ps work.vvvf_cycloflex_tb"
echo ""
echo "O abre ModelSim GUI y:"
echo "  File > Open Project"
echo "  Selecciona la carpeta actual"
echo "  Luego: Simulate > Start Simulation"
echo ""
