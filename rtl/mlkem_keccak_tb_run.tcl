# ============================================================================
# Projeto: Acelerador ML-KEM com Interface AXI4 (Entregável M1.2)
# Arquivo: rtl/mlkem_keccak_tb_run.tcl
# Descrição: Script Tcl de automação do fluxo de compilação (xvlog),
#            elaboração (xelab) e simulação (xsim) do testbench do Motor
#            Keccak (mlkem_keccak_tb.sv) no Vivado Simulator, com suporte a
#            execução em modo no-GUI e modo GUI e exportação concisa dos
#            resultados em rtl/mlkem_keccak_tb_RESULTS.txt.
#
# Formas de Execução:
#   1) Modo batch (a partir da raiz do projeto ou da pasta rtl/):
#        vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs no-gui
#        vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs gui
#        vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs clean
#   2) Modo interativo (Vivado Tcl console):
#        set GUI_MODE "no-gui"   ;# ou "gui"
#        set SCRIPT_TARGET "all" ;# compile | elaborate | run | all | clean | help
#        source rtl/mlkem_keccak_tb_run.tcl
# ============================================================================

# ----------------------------------------------------------------------------
# 1. Definição de Diretórios, Arquivos e Alvos do Projeto
# ----------------------------------------------------------------------------
# Como este script reside em rtl/, RTL_DIR aponta para a própria pasta do
# script e ROOT_DIR aponta para o diretório pai (raiz do repositório).
set RTL_DIR         [file normalize [file dirname [info script]]]
set ROOT_DIR        [file dirname $RTL_DIR]
set RUN_DIR         [file join $ROOT_DIR "work" "mlkem_keccak_tb"]

set TOP_NAME        "mlkem_keccak_tb"
set SNAPSHOT_NAME   "work.${TOP_NAME}"
set WAVE_SCRIPT     [file join $RTL_DIR "mlkem_keccak_tb_wave.tcl"]
set RESULTS_FILE    [file join $RTL_DIR "mlkem_keccak_tb_RESULTS.txt"]

# Lista ordenada de arquivos SystemVerilog (pacote/RTL antes do testbench)
set SV_SOURCE_FILES [list \
    [file join $RTL_DIR "mlkem_keccak.sv"] \
    [file join $RTL_DIR "mlkem_keccak_tb.sv"] \
]

# ----------------------------------------------------------------------------
# 2. Processamento de Argumentos (-tclargs) e Variáveis de Controle
# ----------------------------------------------------------------------------
# Valores padrão: fluxo completo ("all") em modo linha de comando ("no-gui").
if {![info exists SCRIPT_TARGET]} {
    set SCRIPT_TARGET "all"
}
if {![info exists GUI_MODE]} {
    set GUI_MODE "no-gui"
}

# Interpreta argumentos opcionais passados via "-tclargs" no Vivado:
# aceita "gui", "no-gui", "compile", "elaborate", "run", "all", "clean", "help".
if {[info exists argv] && [llength $argv] > 0} {
    foreach arg $argv {
        set arg_lc [string tolower $arg]
        switch -- $arg_lc {
            "gui" -
            "no-gui" {
                set GUI_MODE $arg_lc
            }
            "compile" -
            "elaborate" -
            "run" -
            "all" -
            "clean" -
            "help" {
                set SCRIPT_TARGET $arg_lc
            }
            default {
                puts "\[AVISO\] Argumento desconhecido ignorado: $arg"
            }
        }
    }
}

# ----------------------------------------------------------------------------
# 3. Funções Auxiliares de Verificação de Ferramentas e Diretório de Trabalho
# ----------------------------------------------------------------------------

# Resolve o executável de forma portável (Windows .bat/.exe e Linux)
proc resolve_tool {tool_name} {
    set cmd [auto_execok $tool_name]
    if {[llength $cmd] == 0} {
        puts "\[ERRO\] Ferramenta '$tool_name' nao encontrada no PATH. Carregue o ambiente do Vivado."
        return -code error "Ferramenta ausente: $tool_name"
    }
    return $cmd
}

# Verifica se xvlog, xelab e xsim estão acessíveis antes de iniciar o fluxo
proc check_tools {} {
    puts "\[INFO\] Verificando ferramentas do Vivado Simulator (xvlog, xelab, xsim)..."
    foreach tool {xvlog xelab xsim} {
        set resolved [resolve_tool $tool]
        puts "       $tool -> $resolved"
    }
}

# Executa um subprocesso do XSim (xvlog/xelab/xsim) limpando temporariamente
# variáveis de ambiente RDI_* herdadas do Vivado pai (evita conflito de
# mapeamento de memória no Windows ao disparar xsim dentro de vivado) e
# restaura o ambiente original ao final.
proc exec_vivado_tool {args} {
    global env
    array set saved_rdi {}
    foreach k [array names env RDI_*] {
        set saved_rdi($k) $env($k)
        unset env($k)
    }

    set rc [catch {exec {*}$args >@stdout 2>@stderr} err_msg]

    foreach k [array names saved_rdi] {
        set env($k) $saved_rdi($k)
    }

    if {$rc != 0} {
        return -code error $err_msg
    }
}

# Cria o diretório de trabalho isolado (work/mlkem_keccak_tb)
proc prepare_dir {} {
    global RUN_DIR
    file mkdir $RUN_DIR
}

# ----------------------------------------------------------------------------
# 4. Etapa de Compilação SystemVerilog (xvlog)
# ----------------------------------------------------------------------------
proc compile {} {
    global RUN_DIR RTL_DIR SV_SOURCE_FILES

    puts "\n\[ETAPA 1/3\] Compilando fontes SystemVerilog (xvlog)..."
    prepare_dir

    set prev_dir [pwd]
    cd $RUN_DIR

    set xvlog_cmd [resolve_tool "xvlog"]
    exec_vivado_tool {*}$xvlog_cmd -sv \
        -i $RTL_DIR \
        {*}$SV_SOURCE_FILES \
        -log xvlog_compile.log

    cd $prev_dir
}

# ----------------------------------------------------------------------------
# 5. Etapa de Elaboração do Snapshot de Simulação (xelab)
# ----------------------------------------------------------------------------
proc elaborate {} {
    global RUN_DIR TOP_NAME SNAPSHOT_NAME

    puts "\n\[ETAPA 2/3\] Elaborando snapshot '$SNAPSHOT_NAME' (xelab)..."
    prepare_dir

    set prev_dir [pwd]
    cd $RUN_DIR

    set xelab_cmd [resolve_tool "xelab"]
    exec_vivado_tool {*}$xelab_cmd $TOP_NAME \
        -relax \
        -s $SNAPSHOT_NAME \
        -L work \
        -debug typical \
        -timescale 1ns/1ps \
        -log xelab_elaborate.log

    cd $prev_dir
}

# ----------------------------------------------------------------------------
# 6. Extração Concisa de Resultados para rtl/mlkem_keccak_tb_RESULTS.txt
# ----------------------------------------------------------------------------
# Filtra o log completo do XSim (simulate.log), preservando apenas o relatório
# estruturado do testbench (cabeçalho, linhas [INFO]/[PASS]/[FAIL]/[TIMEOUT],
# resumo final e status geral) para verificação rápida e rastreável.
proc export_results {sim_log_path mode_used} {
    global RESULTS_FILE TOP_NAME

    set timestamp [clock format [clock seconds] -format "%Y-%m-%d %H:%M:%S"]
    set out_fh [open $RESULTS_FILE "w"]

    puts $out_fh "# ============================================================================"
    puts $out_fh "# Relatorio Conciso de Verificacao - Motor Keccak (ML-KEM / NIST FIPS 203)"
    puts $out_fh "# Top Module : $TOP_NAME"
    puts $out_fh "# Modo XSim  : $mode_used"
    puts $out_fh "# Data/Hora  : $timestamp"
    puts $out_fh "# ============================================================================"
    puts $out_fh ""

    if {[file exists $sim_log_path]} {
        set in_fh [open $sim_log_path "r"]
        set found_lines 0

        while {[gets $in_fh line] >= 0} {
            # Seleciona apenas as linhas relevantes emitidas pelo testbench
            if {[regexp {^(===| INICIO DA SIMULACAO| Clock:| RESUMO FINAL| STATUS GERAL|\[INFO|\[PASS|\[FAIL|  \[TIMEOUT)} $line]} {
                puts $out_fh $line
                incr found_lines
            }
        }
        close $in_fh

        if {$found_lines == 0} {
            puts $out_fh "\[AVISO\] Nenhuma linha de resultado encontrada em $sim_log_path."
        }
    } else {
        puts $out_fh "\[ERRO\] Log de simulacao nao encontrado: $sim_log_path"
    }

    close $out_fh
    puts "\[INFO\] Resultados salvos em: $RESULTS_FILE"
}

# ----------------------------------------------------------------------------
# 7. Etapa de Simulação (xsim - Modo no-GUI e Modo GUI)
# ----------------------------------------------------------------------------
proc run_sim {mode_used} {
    global RUN_DIR SNAPSHOT_NAME WAVE_SCRIPT

    puts "\n\[ETAPA 3/3\] Executando simulacao (modo: $mode_used)..."
    prepare_dir

    set prev_dir [pwd]
    cd $RUN_DIR

    set xsim_cmd [resolve_tool "xsim"]
    set sim_log  [file join $RUN_DIR "simulate.log"]

    if {$mode_used eq "gui"} {
        # Modo GUI: abre o visualizador de formas de onda carregando o wave.tcl
        puts "\[INFO\] Abrindo Vivado XSim GUI com script de wave: $WAVE_SCRIPT"
        exec_vivado_tool {*}$xsim_cmd $SNAPSHOT_NAME \
            -wdb "${SNAPSHOT_NAME}.wdb" \
            -log simulate.log \
            -gui \
            -tclbatch $WAVE_SCRIPT
    } else {
        # Modo no-GUI (-R): executa até $finish e encerra o xsim automaticamente
        exec_vivado_tool {*}$xsim_cmd $SNAPSHOT_NAME \
            -R \
            -log simulate.log
    }

    cd $prev_dir

    # Exporta o resumo conciso dos testes para rtl/mlkem_keccak_tb_RESULTS.txt
    export_results $sim_log $mode_used
}

# ----------------------------------------------------------------------------
# 8. Limpeza de Arquivos Temporários e Ajuda de Uso
# ----------------------------------------------------------------------------
proc clean {} {
    global RUN_DIR RESULTS_FILE
    puts "\[INFO\] Removendo diretorio de trabalho: $RUN_DIR"
    file delete -force $RUN_DIR
    if {[file exists $RESULTS_FILE]} {
        puts "\[INFO\] Removendo relatorio anterior: $RESULTS_FILE"
        file delete -force $RESULTS_FILE
    }
}

proc show_help {} {
    puts ""
    puts "Uso de rtl/mlkem_keccak_tb_run.tcl (Vivado XSim):"
    puts "  Modo batch (no-GUI): vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs no-gui"
    puts "  Modo batch (GUI)   : vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs gui"
    puts "  Limpeza            : vivado -mode batch -nojournal -nolog -source rtl/mlkem_keccak_tb_run.tcl -tclargs clean"
    puts ""
    puts "Alvos disponiveis (SCRIPT_TARGET): compile | elaborate | run | all | clean | help"
    puts "Modos disponiveis (GUI_MODE)     : no-gui | gui"
    puts ""
}

# ----------------------------------------------------------------------------
# 9. Controle Principal de Execução do Script
# ----------------------------------------------------------------------------
switch -- $SCRIPT_TARGET {
    "compile" {
        check_tools
        compile
    }
    "elaborate" {
        check_tools
        elaborate
    }
    "run" {
        check_tools
        run_sim $GUI_MODE
    }
    "clean" {
        clean
    }
    "all" {
        check_tools
        compile
        elaborate
        run_sim $GUI_MODE
    }
    default {
        show_help
    }
}
