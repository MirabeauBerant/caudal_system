`timescale 1ns/1ps

module tb_pt100_subsystem;
    
    logic i_clk;
    logic i_rst_n;
    
    // Inputs
    logic signed [15:0] i_adc_raw;
    logic i_valid;
    
    // Outputs
    logic signed [15:0] o_temp_linear;
    logic o_lin_valid;
    
    logic signed [15:0] o_temp_kalman;
    logic o_kal_valid;
    
    // Instantiate pt100_linearizer
    pt100_linearizer u_lin (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_adc_raw(i_adc_raw),
        .i_valid(i_valid),
        .o_temp_q88(o_temp_linear),
        .o_valid(o_lin_valid)
    );
    
    // Instantiate kalman_temp
    kalman_temp u_kalman (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_temp_q88(o_temp_linear),
        .i_valid(o_lin_valid),
        .o_temp_filt(o_temp_kalman),
        .o_valid(o_kal_valid)
    );
    
    // Clock generation (50 MHz)
    initial begin
        i_clk = 0;
        forever #10 i_clk = ~i_clk;
    end
    
    // File IO
    integer fd_in;
    integer fd_out;
    integer r;
    string line;
    logic signed [15:0] expected_lin;
    logic signed [15:0] expected_kal;
    logic signed [15:0] adc_raw_val;
    
    initial begin
        fd_in = $fopen("test_vectors_pt100.csv", "r");
        if (!fd_in) begin
            $display("Error: Could not open test_vectors_pt100.csv");
            $finish;
        end
        
        fd_out = $fopen("pt100_sv_out.csv", "w");
        if (!fd_out) begin
            $display("Error: Could not open pt100_sv_out.csv");
            $finish;
        end
        $fwrite(fd_out, "adc_raw,sv_temp_linear,sv_temp_kalman\n");
        
        // Skip header
        r = $fgets(line, fd_in);
        
        // Reset
        i_rst_n = 0;
        i_adc_raw = 0;
        i_valid = 0;
        
        #100;
        i_rst_n = 1;
        #50;
        
        // Read file and inject data
        while (!$feof(fd_in)) begin
            r = $fscanf(fd_in, "%d,%d,%d\n", adc_raw_val, expected_lin, expected_kal);
            if (r == 3) begin
                @(posedge i_clk);
                i_adc_raw <= adc_raw_val;
                i_valid <= 1;
                
                @(posedge i_clk);
                i_valid <= 0;
                
                // Wait for valid kalman output (pipeline delay is 3 clocks: 2 for lin, 1 for kalman)
                // We'll just wait for o_kal_valid
                @(posedge o_kal_valid);
                // Capture at the next falling edge or just print
                $fwrite(fd_out, "%0d,%0d,%0d\n", adc_raw_val, o_temp_linear, o_temp_kalman);
                
                // Let it idle for a bit to simulate 10Hz sampling
                #1000; 
            end
        end
        
        $fclose(fd_in);
        $fclose(fd_out);
        $display("Simulation completed successfully.");
        $finish;
    end
    
endmodule
