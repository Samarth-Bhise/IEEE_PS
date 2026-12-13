model = 'pv_mppt_boost';
if bdIsLoaded(model), close_system(model, 0); end
if exist([model '.slx'], 'file'), delete([model '.slx']); end

load_system('simulink');
load_system('fl_lib');
load_system('ee_lib');
load_system('nesl_utility');

new_system(model);
open_system(model);

set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', 'FixedStep', '5e-6', 'StopTime', '0.5');

pSolvLib = 'nesl_utility/Solver Configuration';
pSl2Ps   = 'nesl_utility/Simulink-PS Converter';
pPs2Sl   = 'nesl_utility/PS-Simulink Converter';
pGndLib  = 'fl_lib/Electrical/Electrical Elements/Electrical Reference';
pResLib  = 'fl_lib/Electrical/Electrical Elements/Resistor';
pCapLib  = 'fl_lib/Electrical/Electrical Elements/Capacitor';
pIndLib  = 'fl_lib/Electrical/Electrical Elements/Inductor';
pCvsLib  = 'fl_lib/Electrical/Electrical Sources/Controlled Voltage Source';
pCsLib   = 'fl_lib/Electrical/Electrical Sensors/Current Sensor';
pVsLib   = 'fl_lib/Electrical/Electrical Sensors/Voltage Sensor';
pPvLib   = 'ee_lib/Sources/Solar Cell';
pMosLib  = ['ee_lib/Semiconductors &' newline 'Converters/N-Channel MOSFET'];
pDioLib  = ['ee_lib/Semiconductors &' newline 'Converters/Diode'];

% 1. Solver Configuration & Electrical Reference
add_block(pSolvLib, [model '/Solver_Config'], 'Position', [30 25 95 55], 'UseLocalSolver', 'on', 'LocalSolverChoice', 'NE_BACKWARD_EULER_ADVANCER', 'LocalSolverSampleTime', '5e-6');
add_block(pGndLib, [model '/GND'], 'Position', [255 315 285 345]);

% 2. PV Array (60 series cells: Vmpp ~ 29 V, Impp ~ 7.35 A, Pmpp ~ 213 W)
add_block('simulink/Sources/Constant', [model '/Irradiance'], 'Position', [30 105 75 130], 'Value', '1000');
add_block(pSl2Ps, [model '/SL2PS_Ir'], 'Position', [100 105 130 130]);
add_block(pPvLib, [model '/PV_Array'], 'Position', [165 100 225 160]);
set_param([model '/PV_Array'], 'N_series', '60', 'Isc', '7.84', 'Voc', '0.605', 'Ir0', '1000', 'TFIXED', '25');

% 3. PV Sensors -> Bus Creator -> Bus Selector (VPV, IPV)
add_block(pCsLib, [model '/PV_Current_Sensor'], 'Position', [265 115 305 145]);
add_block(pVsLib, [model '/PV_Voltage_Sensor'], 'Position', [240 205 270 245]);
add_block(pPs2Sl, [model '/PS2SL_Vpv'], 'Position', [315 205 345 230]);
add_block(pPs2Sl, [model '/PS2SL_Ipv'], 'Position', [335 145 365 170]);
add_block('simulink/Signal Routing/Bus Creator', [model '/PV_Bus_Creator'], 'Position', [405 165 410 215], 'Inputs', '2');
add_block('simulink/Signal Routing/Bus Selector', [model '/Bus_Selector'], 'Position', [130 365 135 425], 'OutputSignals', 'VPV,IPV');

% 4. Boost Converter Power Stage + Electrical Gate Driver (Gate_CVS)
add_block(pResLib, [model '/Rin'], 'Position', [360 190 380 220], 'Orientation', 'down');
set_param([model '/Rin'], 'R', '0.1');
add_block(pCapLib, [model '/Cin'], 'Position', [360 240 380 270], 'Orientation', 'down');
set_param([model '/Cin'], 'c', '100e-6');
add_block(pIndLib, [model '/L_boost'], 'Position', [425 110 475 130]);
set_param([model '/L_boost'], 'l', '2e-3');
add_block(pMosLib, [model '/MOSFET'], 'Position', [515 190 555 240], 'Orientation', 'down');
set_param([model '/MOSFET'], 'Beta', '50', 'Vth', '1.5');
add_block(pSl2Ps, [model '/SL2PS_Gate'], 'Position', [415 275 445 300]);
add_block(pCvsLib, [model '/Gate_CVS'], 'Position', [465 270 495 310]);
add_block(pDioLib, [model '/Diode'], 'Position', [585 110 625 130]);
add_block(pCapLib, [model '/C_out'], 'Position', [670 185 690 235], 'Orientation', 'down');
set_param([model '/C_out'], 'c', '330e-6');
add_block(pResLib, [model '/R_load'], 'Position', [735 185 755 235], 'Orientation', 'down');
set_param([model '/R_load'], 'R', '16.9');
add_block(pVsLib, [model '/Vout_Sensor'], 'Position', [800 185 830 235]);
add_block(pPs2Sl, [model '/PS2SL_Vout'], 'Position', [865 195 895 220]);

% 5. MPPT & Closed-Loop PI Control
add_block('simulink/Discrete/Unit Delay', [model '/Delay_V'], 'Position', [200 360 235 390], 'SampleTime', '1e-2');
add_block('simulink/Discrete/Unit Delay', [model '/Delay_I'], 'Position', [200 410 235 440], 'SampleTime', '1e-2');
add_block('simulink/User-Defined Functions/MATLAB Function', [model '/MPPT_PO'], 'Position', [285 360 375 440]);

rt = sfroot;
chart = rt.find('-isa', 'Stateflow.EMChart', 'Path', [model '/MPPT_PO']);
chart.Script = sprintf([ ...
    'function Vref = mppt_po(V, I)\n' ...
    'persistent V_prev P_prev Vref_prev\n' ...
    'if isempty(V_prev)\n' ...
    '    V_prev = 0; P_prev = 0; Vref_prev = 28.5;\n' ...
    'end\n' ...
    'deltaV = 0.2; Vmin = 15.0; Vmax = 32.5;\n' ...
    'P = V * I; dV = V - V_prev; dP = P - P_prev;\n' ...
    'if abs(dP) > 1e-3\n' ...
    '    if dP > 0\n' ...
    '        if dV > 0, Vref = Vref_prev + deltaV; else, Vref = Vref_prev - deltaV; end\n' ...
    '    else\n' ...
    '        if dV > 0, Vref = Vref_prev - deltaV; else, Vref = Vref_prev + deltaV; end\n' ...
    '    end\n' ...
    'else\n' ...
    '    Vref = Vref_prev;\n' ...
    'end\n' ...
    'Vref = min(max(Vref, Vmin), Vmax);\n' ...
    'V_prev = V; P_prev = P; Vref_prev = Vref;\n' ...
    'end\n']);

add_block('simulink/Math Operations/Sum', [model '/Error_Sum'], 'Position', [430 380 460 410], 'Inputs', '+-');
add_block('simulink/Discrete/Discrete PID Controller', [model '/PI_Controller'], ...
    'Position', [500 375 550 415], 'Controller', 'PI', 'SampleTime', '5e-6', ...
    'P', '0.05', 'I', '25', 'InitialConditionForIntegrator', '0.5', ...
    'LimitOutput', 'on', 'UpperSaturationLimit', '0.85', 'LowerSaturationLimit', '0.10');
add_block('simulink/Sources/Repeating Sequence', [model '/Sawtooth'], 'Position', [500 445 540 475], 'rep_seq_t', '[0 1e-4]', 'rep_seq_y', '[0 1]');
add_block('simulink/Logic and Bit Operations/Relational Operator', [model '/PWM_Comp'], 'Position', [595 390 630 430], 'Operator', '>=');
add_block('simulink/Signal Attributes/Data Type Conversion', [model '/Bool2Dbl'], 'Position', [645 395 685 425], 'OutDataTypeStr', 'double');
add_block('simulink/Math Operations/Gain', [model '/Gate_Driver'], 'Position', [700 395 730 425], 'Gain', '10');
add_block('simulink/Discrete/Unit Delay', [model '/PWM_Delay'], 'Position', [745 395 775 425], 'SampleTime', '5e-6');

% 6. Power Calculation & Scopes
add_block('simulink/Math Operations/Product', [model '/Power_Calc'], 'Position', [200 485 235 520]);
add_block('simulink/Sinks/Scope', [model '/Scope_PPV'], 'Position', [285 485 320 520]);
add_block('simulink/Sinks/Scope', [model '/Scope_Vout'], 'Position', [935 190 970 225]);

% 7. Wire Physical & Simulink Signals
pSolv = get_param([model '/Solver_Config'], 'PortHandles');
pGnd  = get_param([model '/GND'], 'PortHandles');
pIr   = get_param([model '/Irradiance'], 'PortHandles');
pS2Ir = get_param([model '/SL2PS_Ir'], 'PortHandles');
pPV   = get_param([model '/PV_Array'], 'PortHandles');
pIs   = get_param([model '/PV_Current_Sensor'], 'PortHandles');
pVs1  = get_param([model '/PV_Voltage_Sensor'], 'PortHandles');
pP2V  = get_param([model '/PS2SL_Vpv'], 'PortHandles');
pP2I  = get_param([model '/PS2SL_Ipv'], 'PortHandles');
pBusC = get_param([model '/PV_Bus_Creator'], 'PortHandles');
pBusS = get_param([model '/Bus_Selector'], 'PortHandles');
pRin  = get_param([model '/Rin'], 'PortHandles');
pCin  = get_param([model '/Cin'], 'PortHandles');
pL    = get_param([model '/L_boost'], 'PortHandles');
pMos  = get_param([model '/MOSFET'], 'PortHandles');
pS2G  = get_param([model '/SL2PS_Gate'], 'PortHandles');
pCvs  = get_param([model '/Gate_CVS'], 'PortHandles');
pDio  = get_param([model '/Diode'], 'PortHandles');
pCout = get_param([model '/C_out'], 'PortHandles');
pRld  = get_param([model '/R_load'], 'PortHandles');
pVs2  = get_param([model '/Vout_Sensor'], 'PortHandles');
pP2Vo = get_param([model '/PS2SL_Vout'], 'PortHandles');

add_line(model, pIr.Outport(1), pS2Ir.Inport(1), 'autorouting', 'on');
add_line(model, pS2Ir.RConn(1), pPV.LConn(1), 'autorouting', 'on');
add_line(model, pSolv.RConn(1), pGnd.LConn(1), 'autorouting', 'on');

% Wire Controlled Voltage Source: PS=RConn(1), +=LConn(1), -=RConn(2)
add_line(model, pS2G.RConn(1), pCvs.RConn(1), 'autorouting', 'on');
add_line(model, pCvs.LConn(1), pMos.LConn(1), 'autorouting', 'on');
add_line(model, pCvs.RConn(2), pGnd.LConn(1), 'autorouting', 'on');

% Ground Rail (MOSFET Source is RConn(1))
add_line(model, pPV.RConn(1), pGnd.LConn(1), 'autorouting', 'on');
add_line(model, pCin.RConn(1), pGnd.LConn(1), 'autorouting', 'on');
add_line(model, pMos.RConn(2), pGnd.LConn(1), 'autorouting', 'on');
add_line(model, pCout.RConn(1), pGnd.LConn(1), 'autorouting', 'on');
add_line(model, pRld.RConn(1), pGnd.LConn(1), 'autorouting', 'on');

add_line(model, pPV.LConn(2), pIs.LConn(1), 'autorouting', 'on');
add_line(model, pPV.LConn(2), pVs1.LConn(1), 'autorouting', 'on');
add_line(model, pIs.RConn(2), pRin.LConn(1), 'autorouting', 'on');
add_line(model, pRin.RConn(1), pCin.LConn(1), 'autorouting', 'on');
add_line(model, pIs.RConn(2), pL.LConn(1), 'autorouting', 'on');

% Inductor -> MOSFET Drain (LConn(1)) & Diode Anode
add_line(model, pL.RConn(1), pMos.RConn(1), 'autorouting', 'on');
add_line(model, pL.RConn(1), pDio.LConn(1), 'autorouting', 'on');

add_line(model, pDio.RConn(1), pCout.LConn(1), 'autorouting', 'on');
add_line(model, pDio.RConn(1), pRld.LConn(1), 'autorouting', 'on');
add_line(model, pDio.RConn(1), pVs2.LConn(1), 'autorouting', 'on');

for k = 1:numel(pVs1.RConn)
    try
        add_line(model, pVs1.RConn(k), pP2V.LConn(1), 'autorouting', 'on');
    catch
        add_line(model, pVs1.RConn(k), pGnd.LConn(1), 'autorouting', 'on');
    end
end
for k = 1:numel(pVs2.RConn)
    try
        add_line(model, pVs2.RConn(k), pP2Vo.LConn(1), 'autorouting', 'on');
    catch
        add_line(model, pVs2.RConn(k), pGnd.LConn(1), 'autorouting', 'on');
    end
end
add_line(model, pIs.RConn(1), pP2I.LConn(1), 'autorouting', 'on');

hLineV = add_line(model, pP2V.Outport(1), pBusC.Inport(1), 'autorouting', 'on');
hLineI = add_line(model, pP2I.Outport(1), pBusC.Inport(2), 'autorouting', 'on');
set_param(hLineV, 'Name', 'VPV');
set_param(hLineI, 'Name', 'IPV');
add_line(model, pBusC.Outport(1), pBusS.Inport(1), 'autorouting', 'on');

pDV   = get_param([model '/Delay_V'], 'PortHandles');
pDI   = get_param([model '/Delay_I'], 'PortHandles');
pMppt = get_param([model '/MPPT_PO'], 'PortHandles');
pSum  = get_param([model '/Error_Sum'], 'PortHandles');
pPI   = get_param([model '/PI_Controller'], 'PortHandles');
pSaw  = get_param([model '/Sawtooth'], 'PortHandles');
pPwm  = get_param([model '/PWM_Comp'], 'PortHandles');
pProd = get_param([model '/Power_Calc'], 'PortHandles');
pScP  = get_param([model '/Scope_PPV'], 'PortHandles');
pScV  = get_param([model '/Scope_Vout'], 'PortHandles');

add_line(model, pBusS.Outport(1), pDV.Inport(1), 'autorouting', 'on');
add_line(model, pBusS.Outport(2), pDI.Inport(1), 'autorouting', 'on');
add_line(model, pDV.Outport(1), pMppt.Inport(1), 'autorouting', 'on');
add_line(model, pDI.Outport(1), pMppt.Inport(2), 'autorouting', 'on');
add_line(model, pBusS.Outport(1), pSum.Inport(1), 'autorouting', 'on');
add_line(model, pMppt.Outport(1), pSum.Inport(2), 'autorouting', 'on');
add_line(model, pSum.Outport(1), pPI.Inport(1), 'autorouting', 'on');
add_line(model, pPI.Outport(1), pPwm.Inport(1), 'autorouting', 'on');
add_line(model, pSaw.Outport(1), pPwm.Inport(2), 'autorouting', 'on');
add_line(model, 'PWM_Comp/1', 'Bool2Dbl/1', 'autorouting', 'on');
add_line(model, 'Bool2Dbl/1', 'Gate_Driver/1', 'autorouting', 'on');
add_line(model, 'Gate_Driver/1', 'PWM_Delay/1', 'autorouting', 'on');
add_line(model, 'PWM_Delay/1', 'SL2PS_Gate/1', 'autorouting', 'on');

add_line(model, pBusS.Outport(1), pProd.Inport(1), 'autorouting', 'on');
add_line(model, pBusS.Outport(2), pProd.Inport(2), 'autorouting', 'on');
add_line(model, pProd.Outport(1), pScP.Inport(1), 'autorouting', 'on');
add_line(model, pP2Vo.Outport(1), pScV.Inport(1), 'autorouting', 'on');

save_system(model);
disp('Model built and saved successfully!');