# ============================================================================
# Projeto: Acelerador ML-KEM com Interface AXI4 (Entregável M1.2)
# Arquivo: rtl/mlkem_keccak_tb_wave.tcl
# Descrição: Script Tcl de configuração de formas de onda (Wave) para o
#            simulador Vivado XSim em modo GUI, organizando os sinais do
#            testbench (mlkem_keccak_tb) e do DUT (mlkem_keccak_engine) em
#            grupos temáticos para depuração visual.
# Referência Normativa: NIST FIPS 203 (ML-KEM) / NIST FIPS 202 (SHA-3/Keccak)
# ============================================================================

# ----------------------------------------------------------------------------
# 1. Registro de Sinais na Base de Formas de Onda (.wdb)
# ----------------------------------------------------------------------------
# Registra recursivamente todos os sinais do testbench e do DUT para permitir
# inspeção completa após o término da simulação.
log_wave -recursive *

# ----------------------------------------------------------------------------
# 2. Grupo 1: Clock, Reset e Telemetria de Execução do Testbench
# ----------------------------------------------------------------------------
add_wave_divider "Clock, Reset e Telemetria (TB)" -color #00BFFF
set grp_tb [add_wave_group "TB_Clock_e_Telemetria"]
add_wave -into $grp_tb /mlkem_keccak_tb/clk_i
add_wave -into $grp_tb /mlkem_keccak_tb/rst_ni
add_wave -into $grp_tb -radix unsigned /mlkem_keccak_tb/cycle_cnt
add_wave -into $grp_tb -radix unsigned /mlkem_keccak_tb/total_tests
add_wave -into $grp_tb -radix unsigned /mlkem_keccak_tb/pass_tests
add_wave -into $grp_tb -radix unsigned /mlkem_keccak_tb/fail_tests

# ----------------------------------------------------------------------------
# 3. Grupo 2: Interface de Controle Criptográfico e Sinais de Status
# ----------------------------------------------------------------------------
add_wave_divider "Controle Criptografico e Status" -color #32CD32
set grp_ctrl [add_wave_group "Controle_e_Status"]
add_wave -into $grp_ctrl /mlkem_keccak_tb/start_i
add_wave -into $grp_ctrl /mlkem_keccak_tb/mode_i
add_wave -into $grp_ctrl /mlkem_keccak_tb/cmd_i
add_wave -into $grp_ctrl /mlkem_keccak_tb/zeroize_i
add_wave -into $grp_ctrl /mlkem_keccak_tb/ready_o
add_wave -into $grp_ctrl /mlkem_keccak_tb/busy_o
add_wave -into $grp_ctrl /mlkem_keccak_tb/done_o
add_wave -into $grp_ctrl /mlkem_keccak_tb/error_o

# ----------------------------------------------------------------------------
# 4. Grupo 3: Stream de Entrada de Dados (Fase Sponge Absorb)
# ----------------------------------------------------------------------------
add_wave_divider "Entrada de Dados (Absorb)" -color #FFA500
set grp_in [add_wave_group "Stream_Entrada_Absorb"]
add_wave -into $grp_in /mlkem_keccak_tb/data_in_valid_i
add_wave -into $grp_in /mlkem_keccak_tb/data_in_ready_o
add_wave -into $grp_in /mlkem_keccak_tb/data_in_last_i
add_wave -into $grp_in -radix unsigned /mlkem_keccak_tb/data_in_bytes_i
add_wave -into $grp_in -radix hex /mlkem_keccak_tb/data_in_i

# ----------------------------------------------------------------------------
# 5. Grupo 4: Stream de Saída de Dados (Fase Sponge Squeeze / Digest)
# ----------------------------------------------------------------------------
add_wave_divider "Saida de Dados (Squeeze)" -color #FF69B4
set grp_out [add_wave_group "Stream_Saida_Squeeze"]
add_wave -into $grp_out /mlkem_keccak_tb/data_out_valid_o
add_wave -into $grp_out /mlkem_keccak_tb/data_out_ready_i
add_wave -into $grp_out /mlkem_keccak_tb/data_out_last_o
add_wave -into $grp_out -radix hex /mlkem_keccak_tb/data_out_o

# ----------------------------------------------------------------------------
# 6. Grupo 5: Registradores Internos da FSM do Motor Keccak (u_dut)
# ----------------------------------------------------------------------------
add_wave_divider "FSM Interna do Motor Keccak (DUT)" -color #9370DB
set grp_dut [add_wave_group "DUT_FSM_Interna"]
add_wave -into $grp_dut /mlkem_keccak_tb/u_dut/state_q
add_wave -into $grp_dut /mlkem_keccak_tb/u_dut/mode_q
add_wave -into $grp_dut -radix unsigned /mlkem_keccak_tb/u_dut/round_cnt_q
add_wave -into $grp_dut -radix unsigned /mlkem_keccak_tb/u_dut/absorb_pos_q
add_wave -into $grp_dut -radix unsigned /mlkem_keccak_tb/u_dut/squeeze_pos_q
add_wave -into $grp_dut -radix unsigned /mlkem_keccak_tb/u_dut/squeeze_limit_q
add_wave -into $grp_dut /mlkem_keccak_tb/u_dut/perm_return_q
add_wave -into $grp_dut /mlkem_keccak_tb/u_dut/pending_valid_q

# ----------------------------------------------------------------------------
# 7. Execução Completa da Simulação
# ----------------------------------------------------------------------------
# Executa até o comando $finish do testbench e reporta o instante final.
run all
puts "\[WAVE\] Simulacao concluida no instante [current_time]."
