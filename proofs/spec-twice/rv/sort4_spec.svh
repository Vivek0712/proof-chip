// The specification of sort4 in SystemVerilog. The proof (sort4_props.sv) and the comparison with
// the AnTT specification (tb_vectors.sv) include this one file. The AnTT side is specs/Lib.antt.

// ascending: each word is at most the next one, as unsigned numbers.
function automatic ascending(input [31:0] w0, w1, w2, w3);
    ascending = (w0 <= w1) && (w1 <= w2) && (w2 <= w3);
endfunction

// count: how many of the four words are equal to v.
function automatic [2:0] count(input [31:0] v, w0, w1, w2, w3);
    count = {2'b0, w0 == v} + {2'b0, w1 == v} + {2'b0, w2 == v} + {2'b0, w3 == v};
endfunction
