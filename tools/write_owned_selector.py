"""Recreate the immutable authored PMM v2/PMX controls. No external assets."""
import base64,hashlib,sys,zlib,struct
from pathlib import Path

DATA={
    'SelectorTarget.pmx':(817, '1f97aa78cf6a96cd3f50e2efab5a665e40231cb1cef7df55a7c1075d625cbb66', (
        'c-'
        'jl_jZk1<U~u4IU|<0Q86Yp1A(bHqh?5yg81fm47(y5lfn+*Rq=bQxyctm5pP`%~56DYlP+%xVQ>y^vWddchfqFnX6oBHXKvk6JWC'
        'Q9vdnV_=teGzz7*IgNemIj6B4BT9EKHn2V5l50Hs*FD#zY6aCNe=40^LZQLZH<Sc&&yhWJBVEoWl&ntU%0y<U}5DxE26It&pJ<7-'
        'H!BvuAvO7B<-'
        'RANpzwu^h!xpsUZ=!Z0JcB#8VE1<(LtgSrElq!@yLF_#aFA!IfbIKs4oXekr}`M}b7z?jbf$GjsJ5m4;FOo0J8yrwu|5dj4>epAo'
        '^0798`(f'
    )),
    'SelectorSubject.pmx':(612, '9abda815059b58c356a11188678be3fd137c263bdc99c852cb54610a7195ccaa', (
        'c-'
        'jl_jZk1<U~u4IU|<0QIUp~XA(bHqh?5yg81fm4fc#R1B!(=g2w@dwKo$NB<qUa1ehPyELou3a1t2dID4WfY$dC>cR{)Bq0##9>lN'
        'qSf*w}dgteGzz7*IgNemIj6B47_xXit<v2C%8zjsz7lL-'
        '|Z_F$m2A_D})PxrM+WO2y!xJ#)tP>=_@RYi8QPEJU)%9wHCHjOdae@;?+nZDoeK0T`bQLBJr(2L=r?8wwm@T0yiFih&>(x&hVZ0A'
        'W5bD$x1JCcuCkiV5fd0FfA6{Q'
    )),
    'selector-stable.pmm':(12939, '86bb9c3fe3fee75596a0bb53ad857ce8df7ee6eff93d9ad8360775ece9954940', (
        'c-'
        'rmScXU&A9ER~EEiDvi8D$hoTlN$yqN0MeRdFIyRGfg7(L$h>B`U=&xWU0t0r$cI;ugfMpn?i+9Jo<&3o6*RJSlDZ#&M4NkNnPgPL'
        'q5;_hvLVP0zV~!iAHDg-'
        '2)g3XdO=pEYW5L4HwIc6N4`z_t}%T3jHox$Mfu+~Bqq2nCY+=NIM=Ee;nA7+f?gzc}h@<!hbCjG7quf2}yZcKyQP;>6t1Lx+cpa`'
        '~B85tY7>|Nf&$O)V&>SZrOAv;A_s-Evt@>@7pwU#HS16?tC%zDsia9^%<L6mx6cf2^&eSMWdjO$P(Pl*rq?|F|I|OD{xUkGlH*I~'
        '+ohqamSZxUeuhq2ldZOIPr}I2b~I`(OyN)t|hjbLdarlx0s+&$iM#G_vntg-'
        '2Ocg(4FUvZ^AELL9tRMf~=U^FTE#s*zNJ6$vDjXhkAPRkxx#N!75T21zAZkwj88t*A*-'
        'wXCQ`Qnjt9O;X8LB$HH%6)7ZD$BH^6Ro9BTBvsFfdL&ifiuxp#YDFqZHL#)qNj0>hAxSl|q7g|owxTgfrCE_iQcbLALQ+kwXi8G)'
        'R-}_uGb@^rRE8B9B$a7JCP`&kkwsF?t!PeCEv#rkQZ21$Nm8w>Xhl-'
        '3t!PbBZLDZRQf;khOH%EuXh%}*t!PhD9jxd;QXQ@6NK&2rCpSs$WW`P-'
        ')!B;9B(<{@JCjtl71<=Uixs<&R2M6{kkqbL>`GEyt>{WpyIHXtN$qaM?j*H`6?>3WH!Hf4)Sg!CNm6@Ru@_10ZN=Us)!mBjB-'
        'O);9wfDo75h*RzG74rkuM)o`&zLtN#$CROHz4O<dM{VR_sSo`&+R;NgZIt0VLJaik>8OpcMy_)InApL{bM^aWF|8V#OgOb*L4GlG'
        'I^V97a;Ttms8jhg)$tN%gj(H%axeq7O;+wW2Rc^|PWMN%gm)KS>R+VgN}UVZ{+7HPDKIBz2?}N0QW0RvblAM_X|;Ne!}M5J??l#W'
        '5sxtQE(S)NxiEM^eXIaXd+#V8sa}b)pp~lGI=;29wkfD~6ENP%DO#)JayHL{j-y<df9NR-'
        '8;y!>kxaQp2qnPEsSR7(r4atr$sC1y&T0RG}4xBsI#4Q6x3miqRw$wjxYYW2_iMQe&+cOHxHv6p_>^R-'
        '8go#a0xP)Ho}~k<@rA#*@?pD<+WCL@Oqe)Fdk=k<_VHoJvxYt(Z(wr&)0tNu6%R=_GZA6=#st6f35XREZTOBsJBFsU&r#6=#yvSy'
        'r4yQfFInHc6dh#W^H(t`+B!)Ol8%M^fioaXv|1V8sO_HO-1?BsJZN=_GZb6&I4!MOIuyQWslsF-cuw#U&(lsTG%!)MZv&MpBnsaX'
        'CrNuwn*D&9q`BNnK&Z6(n_~6<3nfRaRU@Qde7XHA&5~VirlwwqiC(&9Pz*NzJulE=gTu#Wf^#trgdj)OA)|M^f{wm`76ct(Z?z3#'
        '?c`QrBB?JxSeQ#SJ8NqZK!j)J<00L{c|faWhHXV#O^ab*mM(lGJTh+(uHjTX8!{-C@NYBz311caqdXD;AQ}T~^#hQg>T%H%Z-'
        'N#XTf-uNC)_)FLYuk<?-'
        '<7L(L{R@_HYORQKzQukYNKS@1c#RDYupcN02)I(N0L{bl1@i0j}V#OmQ^{5q(lGI~XJVsJWtyoG@%dA*NQjc5lI7uzHVmV1YVZ{?'
        '9^`sR~lGIaHJVjDZTk$kWJ!8c)B=xKn&yv)0Ry;>i&s*_4Nxfjj3naC|iWMZa(u$QN^`aFolGIC9yhKtjTk$eUt+HYjNv*bGHA%f'
        '<#VaKBsui!2)N59}MpA36SVK~4tyoJ^uUqjtNxfmk8zl9n6>pN%TUNY9Qg2)FHc7o>#XBVRt`+Z+)H*BHk<@!uyhl>+Tk$?gePG2'
        '0B=w;cAClC1E7p_LM^=19QXgCKF-d)5#U~{7sTH4+)Mr+FMpB<!@i|F-VZ|3DwZV!FB=w~gUy{^UR(wTLUt94tNo}-'
        'ZBT0Q@#Wy7Ntrg#r)OS{VM^fKg@jXfXV8st4^`jL(lGIOD{6tbeTk$hVZL(q$No}@bGfDko#V;iFs};YJ)NfY&Mp9d>*g{fUt=LL'
        'ixTUIyoZhjOlU%BbvRhFhD?*V;X>nG>F_DV5BA$s<H7lwykxH;4fr(V26^Trws#{T=iBt_MYA}&XvLcCzR81>tGLfofMJ*;$wXLY'
        'lL@L>eWF}H6R-`bIs$)eRCQ@~+sLMpEo)z_&NY%HZJ`<@_D^i(AHL#)q6RCz)G-'
        'M*x$cjcxq#9e%n2A)H6=_VQnpn|<iBwZ7nlh0}w<4X1R5L4@F_Fr!B7=!krWKh?q_V8YVj|VtisnqDT3FG7iBwA~S~8JpWko9{Qm'
        'w6M%|xn=6>XSEwY8!x6RCDqv|}RG-ir22q&is9fr(T{D>^cf>J*H1=3XaM!2WIcXI91CR@r^@{d8Tv?PpeQtldPPz*v4FV@73PaS'
        'yuOH818PoINWoC(^cmv`dzjpA-'
        '3q!}7H*wEeu_$cwvU?N~cjtX1}faZFyQ{Ln7R3B;{jk)E4WPRb6nsHLe?6%pLfw_Ep0cMyF;^vBU(Jrh6HZNbW4kpsU2zy(&b'
    )),
    'selector-alternating.pmm':(12939, '132ce5b8c18ea13319620faf6946771c9b45fb6192a186256a56ea1229158e7e', (
        'c-'
        'rlncXU&A97mJ1v{0aBlu;<9?9mDpQBlC!s;DT+QgI7d87%~B*^aumpdbqFy%+Am5Zr<aZdvXHC<2P0g8h`6((#Go9Q7ahopal~eD'
        'Aw2N%L~jb6($Y!Ng(V(dm7{<3{AAj~bkxSD2oamDMG%eZ`g#69{Z6-'
        'B_0s+`a;#K;nSBg1n(c;lhD~3y0+uRobk$)oIMA34#CDiqUJ=KO8QK&lx>*c(^c!-?`<bk{9yde-'
        'z2d`T6CEZWm|oxE*WvoSz+i&k)DUEO}Cq=jD%Gob3y->>Y}_w~ile@5(FqAN{3+fnZYP?LJ`akdY-fDsNZX{QsQ}p~%?~*DG955F'
        'TIt{%s{I_+Ok1p}&1H1lj9P-qP9dCvVEqC#h#!;T;-j2g^Om3RWocBZL)WJ24RA<gMC>-'
        'SKfAsAe10KvtY>#DT1M+lU8Q)or6X$f{u*H9%H^Z6tuKnzm6BWYw~bS|F>oZPW%?iMEjlvXX2g31ro=jXEH!u5Hu>S@mqA9>}V18'
        '}&g}vTY=TtOmBx0Aw|^jfNnrk!>^rS&eO@F~~}>jTDg8#5S6Mtfscn6lA5^Mk>f^W*f~wR+??3fvo1X(Hvx@+eSLbYGE5KKvqlJX'
        'bG}f*+wgn)!H^%gRC~T(FSC-wT-'
        'qQtDSAM16l2Dqdmy#U>hAkR!7_D2(mJ4BLie*+D0bG+Ql|@0a=}FqZ7#LY#W_HR+epKfvjC^V^@&X#WuQttley5H;~oUHoAhW-'
        'ECuckhO<x>;ba&w2eJMRyW(|2D0|DjlDqD-nOwf$m(tz-9c6l+vowZdfG-$khPC(>;padicz%@`SKxaU)$IhWaZdK4#>*2ja-'
        'nmpKa_1vi7%){Xy0Nws8Q+>SY_fK-Ph_aUjS#$TkiFSqIz3!62)*ZS)3NhuFp;AnQ=uI22^{v5h_;>oD6m3}hW{8;66ezP8a9Wc9'
        'O+ejuyAZS)6O18ide$Qo!H13}giws8c=I?^_d1X)Mf#!(<^kZlYCSx4K((ID#>+c*Yf9cvrMf~@0g<2aCYylos0vQDs#6F}C9ws9'
        'iJI>|Op0$GD?V=%}XVjDw1)==9R3bIbNjgvuEo^9lTtW#{`6p%H{Him($;kGdxWR0+m5g==%ZHxq2`L>Y{vI=aY0A!7_jZq+Lv~7'
        '$ASz+4<gRC*OF$QFvY8$75tU}u;1X-uq#%Um{$To^V)>zvZ3$n)9#yF5Q-'
        'ZsXAtO>R;0c1_Ijfo&@l5I=^S(9yJGRQjJHckgwXV}IWAnQ!qI1^-@WgBOKtYX_J23cp@#@Qh29NRbtWSwgp=Yp*BY~wtTb-rz!5'
        '3(+>jSE25g|=}a$hycjE&^E>+s4Hp>k`|z1Y})m8<&Et%WUH^kaf9jTn@6Xu#GD~))d>A0<xys##E4XrEOdZvaYg?t3cK?+n5Hjr'
        'rXAJkae|fTn(~j*v1Tyb&YLY1G28QjcY;HOxu_VvS!)FERc1bZCnSkuD6ZrLDmhnaRbP@(Kc=bSvT3nO(5%L+qfBI-'
        'C`TJfUH|><5rM$n{C_%vTnDH+d<YHws8l@y3;o91X*|4#$6!mZrivUWZh#M_kgT>ZR1{$b)RkA2eR(Bjr&2?1Ge!1$a>H=9t2qr*'
        '~UX4>tWk?7-'
        'T(S8;^jj*|sqoWIbvdkAkenY~wMI^|)<34zixGjVD0XleY0B$a=~)o&s4<+s4x%>lxd424p>J8_$BQ=WOFSkTu6P=76lZwlNoE&9'
        'jYpAZxyD%m-P|+s5-CYk_Sn09gxdV<E_T!8Tq1Sufhgiy-SI+jt3Ny=)sVgREC<;}wwgs%^XqvR<=|*Fe_mw(&a1T4WoGK-Oa0SP'
        'Zh>u#GoB)|<BRCdhirHr@hROKf8a$XaR}OF`D#w(&N|ddD{20a@?b#=9WvJ==H>WW8@2?}MxlY~urv^`UKi2(mu1jgLUqGTT@NvX'
        '<M%a*(ycHdcVFmA0`GWUaD|RUqqQ+xQq{ePSD*fUHk#<5Q6JnQeRqvOc$s&q3A~w($kX`qDPO1X*9%##bQgYuor5WPM{B-+-'
        ')dZR1;zwc0jTgRC{Su?A$VwT-nP>pR={4rG0A8{dPhb+)k%Wc^?pKY*<Dwy_>$ZLp0EAZw#-'
        'Yy??9+QyF{>nGdz31n@ujZGlyXWRH0WNo&M%^+)wZEOKqzu3kvAnRA#_!VURW*fhOtgW`O6=ZF*jcu@%d#W}fmv?OABA2R-'
        '(tEK&wh@X<N{F$I7$&k}Z6lV6tZKGVjft!{+lXT#E8aHZnaHYc8`YV}s$m;7n8-@7jRYpLYT8CkCbDYTMlB|?YTHI_CbAN3Baw-'
        '$B-'
        '==0BCC#V)L|m4u5Hw1BCDQl)MFy6zHQWJA}iT8l9|YAU>gmX$ZBXC4VlPlWE+i`$ZBjGjhV<wv5gcavYOaN6DG2n+D20*vQlj$m5'
        'Hoow$Y4<tTfw5V<M}$Z8T>hE8RBInaFBk8!ec~YH1rSnaFBo8?BhgYHb^>naFBm8*P}#YHJ&9naFBq8||3LYHu6unaJv38y%R)>S'
        '!AsnaIkpjSMETGHoN1Nd}khRc-'
        't;%VmSnj?;C)_TT9_(K3}UU@W_kF|DFszM$J(bE7`OSu<0zBW(XiyLevNHIaWfEL*EWJFfeUytq5p&b4zzTcuwZ$K-'
        '~}PVM6CK+NJrsW}N{O6iGKX=y5}iV<AXuUn4_2dI2U<&UGkdL@3e`+_?@z)FAq4t|4IN&'
    )),
}
root=Path(sys.argv[1])
mode=sys.argv[2]
if mode not in ("stable","alternating"): raise SystemExit("Choose one authored mode")
root.mkdir()
for name in ("SelectorTarget.pmx","SelectorSubject.pmx",f"selector-{mode}.pmm"):
    count,pin,compressed=DATA[name]
    data=zlib.decompress(base64.b85decode(compressed))
    assert len(data)==count and hashlib.sha256(data).hexdigest()==pin
    if name.endswith(".pmm"):
        assert struct.unpack_from("<3f",data,1278)==(0.,0.,0.)
        assert struct.unpack_from("<3f",data,1344)==(.5,.5,0.)
        frozen=bytearray(data)
        for offset in (1278,1344):
            struct.pack_into("<3f",frozen,offset,.125,.25,0.)
        assert [i for i,(a,b) in enumerate(zip(data,frozen)) if a!=b]==[1281,1284,1285,1347,1350,1351]
        pins={"stable":"70caccf9ffa15a6734e9da0c38931f9e55cfc027e9c7a0eb3f8970296feaad38",
              "alternating":"d51b78703a72d675106719aac7145019bfedb09e1b17338c933f558c56581ee0"}
        assert hashlib.sha256(frozen).hexdigest()==pins[mode]
        data=frozen
    (root/name).write_bytes(data)

