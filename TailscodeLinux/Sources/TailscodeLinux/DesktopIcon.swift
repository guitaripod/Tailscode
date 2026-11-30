/// The app's icon as `DesktopIntegration` installs it for a binary the person built, written by
/// `scripts/app-icon/make.py` from the same source as every other client's icon.
enum DesktopIcon {
    static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
        <defs>
        <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1024" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#18206E"/>
        <stop offset="1" stop-color="#070B26"/>
        </linearGradient>
        <linearGradient id="glass" x1="0" y1="300" x2="0" y2="780" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#FFFFFF"/>
        <stop offset="1" stop-color="#D6E4EE"/>
        </linearGradient>
        <linearGradient id="amber" x1="0" y1="668" x2="0" y2="772" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#FFC45E"/>
        <stop offset="1" stop-color="#E8962A"/>
        </linearGradient>
        <linearGradient id="ray" x1="0" y1="1" x2="0" y2="0">
        <stop offset="0" stop-color="#5CFFB8" stop-opacity="0.95"/>
        <stop offset="0.3" stop-color="#22D3EE" stop-opacity="0.6"/>
        <stop offset="0.65" stop-color="#8B5CF6" stop-opacity="0.28"/>
        <stop offset="1" stop-color="#F472B6" stop-opacity="0"/>
        </linearGradient>
        <filter id="soft" x="-10%" y="-30%" width="120%" height="160%">
        <feGaussianBlur stdDeviation="16"/>
        </filter>
        <filter id="rays" x="-5%" y="-10%" width="110%" height="120%">
        <feGaussianBlur stdDeviation="5"/>
        </filter>
        <filter id="lift" x="-20%" y="-20%" width="140%" height="140%">
        <feDropShadow dx="0" dy="14" stdDeviation="18" flood-color="#000000" flood-opacity="0.35"/>
        </filter>
        <clipPath id="tile">
        <rect width="1024" height="1024" rx="232"/>
        </clipPath>
        </defs>
        <g transform="translate(61.44 61.44) scale(0.88)">
        <g filter="url(#lift)">
        <rect width="1024" height="1024" rx="232" fill="url(#sky)"/>
        </g>
        <g clip-path="url(#tile)">
        <path d="M -40 872.5 L -8 869.3 L 24 865.4 L 56 860.6 L 88 854.6 L 120 847.1 L 152 837.9 L 184 827.0 L 216 814.3 L 248 799.7 L 280 783.3 L 312 765.1 L 344 745.3 L 376 724.2 L 408 701.8 L 440 678.6 L 472 654.9 L 504 630.9 L 536 606.9 L 568 583.4 L 600 560.6 L 632 538.8 L 664 518.2 L 696 499.2 L 728 481.8 L 760 466.2 L 792 452.5 L 824 440.7 L 856 430.6 L 888 422.3 L 920 415.5 L 952 410.0 L 984 405.7 L 1016 402.2 L 1048 399.1" fill="none" stroke="#5CFFB8" stroke-width="90" stroke-opacity="0.360" filter="url(#soft)"/>
        <path d="M -40 812.5 L -8 809.3 L 24 805.4 L 56 800.6 L 88 794.6 L 120 787.1 L 152 777.9 L 184 767.0 L 216 754.3 L 248 739.7 L 280 723.3 L 312 705.1 L 344 685.3 L 376 664.2 L 408 641.8 L 440 618.6 L 472 594.9 L 504 570.9 L 536 546.9 L 568 523.4 L 600 500.6 L 632 478.8 L 664 458.2 L 696 439.2 L 728 421.8 L 760 406.2 L 792 392.5 L 824 380.7 L 856 370.6 L 888 362.3 L 920 355.5 L 952 350.0 L 984 345.7 L 1016 342.2 L 1048 339.1" fill="none" stroke="#30DEE0" stroke-width="90" stroke-opacity="0.267" filter="url(#soft)"/>
        <path d="M -40 752.5 L -8 749.3 L 24 745.4 L 56 740.6 L 88 734.6 L 120 727.1 L 152 717.9 L 184 707.0 L 216 694.3 L 248 679.7 L 280 663.3 L 312 645.1 L 344 625.3 L 376 604.2 L 408 581.8 L 440 558.6 L 472 534.9 L 504 510.9 L 536 486.9 L 568 463.4 L 600 440.6 L 632 418.8 L 664 398.2 L 696 379.2 L 728 361.8 L 760 346.2 L 792 332.5 L 824 320.7 L 856 310.6 L 888 302.3 L 920 295.5 L 952 290.0 L 984 285.7 L 1016 282.2 L 1048 279.1" fill="none" stroke="#5698F2" stroke-width="90" stroke-opacity="0.179" filter="url(#soft)"/>
        <path d="M -40 692.5 L -8 689.3 L 24 685.4 L 56 680.6 L 88 674.6 L 120 667.1 L 152 657.9 L 184 647.0 L 216 634.3 L 248 619.7 L 280 603.3 L 312 585.1 L 344 565.3 L 376 544.2 L 408 521.8 L 440 498.6 L 472 474.9 L 504 450.9 L 536 426.9 L 568 403.4 L 600 380.6 L 632 358.8 L 664 338.2 L 696 319.2 L 728 301.8 L 760 286.2 L 792 272.5 L 824 260.7 L 856 250.6 L 888 242.3 L 920 235.5 L 952 230.0 L 984 225.7 L 1016 222.2 L 1048 219.1" fill="none" stroke="#A562E6" stroke-width="90" stroke-opacity="0.101" filter="url(#soft)"/>
        <path d="M -40 632.5 L -8 629.3 L 24 625.4 L 56 620.6 L 88 614.6 L 120 607.1 L 152 597.9 L 184 587.0 L 216 574.3 L 248 559.7 L 280 543.3 L 312 525.1 L 344 505.3 L 376 484.2 L 408 461.8 L 440 438.6 L 472 414.9 L 504 390.9 L 536 366.9 L 568 343.4 L 600 320.6 L 632 298.8 L 664 278.2 L 696 259.2 L 728 241.8 L 760 226.2 L 792 212.5 L 824 200.7 L 856 190.6 L 888 182.3 L 920 175.5 L 952 170.0 L 984 165.7 L 1016 162.2 L 1048 159.1" fill="none" stroke="#F472B6" stroke-width="90" stroke-opacity="0.040" filter="url(#soft)"/>
        <g filter="url(#rays)">
        <rect x="-12" y="476" width="13" height="448" fill="url(#ray)" fill-opacity="0.60"/>
        <rect x="0" y="474" width="13" height="448" fill="url(#ray)" fill-opacity="0.60"/>
        <rect x="12" y="483" width="13" height="438" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="24" y="535" width="13" height="384" fill="url(#ray)" fill-opacity="0.46"/>
        <rect x="36" y="510" width="13" height="407" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="48" y="456" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="60" y="419" width="13" height="495" fill="url(#ray)" fill-opacity="0.71"/>
        <rect x="72" y="396" width="13" height="516" fill="url(#ray)" fill-opacity="0.75"/>
        <rect x="84" y="472" width="13" height="437" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="96" y="502" width="13" height="405" fill="url(#ray)" fill-opacity="0.50"/>
        <rect x="108" y="468" width="13" height="436" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="120" y="428" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="132" y="408" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="144" y="372" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="156" y="400" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="168" y="383" width="13" height="504" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="180" y="409" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="192" y="412" width="13" height="466" fill="url(#ray)" fill-opacity="0.64"/>
        <rect x="204" y="441" width="13" height="433" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="216" y="457" width="13" height="412" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="228" y="418" width="13" height="445" fill="url(#ray)" fill-opacity="0.59"/>
        <rect x="240" y="384" width="13" height="474" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="252" y="384" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="264" y="406" width="13" height="440" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="276" y="433" width="13" height="406" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="288" y="449" width="13" height="384" fill="url(#ray)" fill-opacity="0.45"/>
        <rect x="300" y="415" width="13" height="411" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="312" y="365" width="13" height="454" fill="url(#ray)" fill-opacity="0.61"/>
        <rect x="324" y="313" width="13" height="499" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="336" y="316" width="13" height="488" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="348" y="303" width="13" height="494" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="360" y="299" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="372" y="264" width="13" height="517" fill="url(#ray)" fill-opacity="0.76"/>
        <rect x="384" y="275" width="13" height="497" fill="url(#ray)" fill-opacity="0.71"/>
        <rect x="396" y="273" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="408" y="246" width="13" height="510" fill="url(#ray)" fill-opacity="0.74"/>
        <rect x="420" y="256" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="432" y="276" width="13" height="463" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="444" y="242" width="13" height="487" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="456" y="210" width="13" height="511" fill="url(#ray)" fill-opacity="0.74"/>
        <rect x="468" y="237" width="13" height="475" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="480" y="229" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="492" y="235" width="13" height="459" fill="url(#ray)" fill-opacity="0.62"/>
        <rect x="504" y="182" width="13" height="503" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="516" y="171" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="528" y="129" width="13" height="537" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="540" y="135" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="552" y="135" width="13" height="514" fill="url(#ray)" fill-opacity="0.75"/>
        <rect x="564" y="172" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="576" y="178" width="13" height="454" fill="url(#ray)" fill-opacity="0.61"/>
        <rect x="588" y="202" width="13" height="421" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="600" y="216" width="13" height="399" fill="url(#ray)" fill-opacity="0.49"/>
        <rect x="612" y="136" width="13" height="470" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="624" y="162" width="13" height="437" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="636" y="181" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="648" y="153" width="13" height="430" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="660" y="146" width="13" height="429" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="672" y="135" width="13" height="432" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="684" y="145" width="13" height="415" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="696" y="154" width="13" height="399" fill="url(#ray)" fill-opacity="0.49"/>
        <rect x="708" y="152" width="13" height="394" fill="url(#ray)" fill-opacity="0.48"/>
        <rect x="720" y="131" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="732" y="65" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="744" y="66" width="13" height="462" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="756" y="-17" width="13" height="539" fill="url(#ray)" fill-opacity="0.81"/>
        <rect x="768" y="12" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="780" y="51" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="792" y="18" width="13" height="489" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="804" y="-5" width="13" height="507" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="816" y="-37" width="13" height="535" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="828" y="-26" width="13" height="519" fill="url(#ray)" fill-opacity="0.76"/>
        <rect x="840" y="-34" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="852" y="-50" width="13" height="536" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="864" y="-5" width="13" height="487" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="876" y="-22" width="13" height="501" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="888" y="-31" width="13" height="507" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="900" y="-100" width="13" height="573" fill="url(#ray)" fill-opacity="0.88"/>
        <rect x="912" y="-34" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="924" y="8" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="936" y="-8" width="13" height="474" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="948" y="42" width="13" height="422" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="960" y="53" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="972" y="101" width="13" height="360" fill="url(#ray)" fill-opacity="0.40"/>
        <rect x="984" y="82" width="13" height="378" fill="url(#ray)" fill-opacity="0.44"/>
        <rect x="996" y="37" width="13" height="421" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="1008" y="54" width="13" height="403" fill="url(#ray)" fill-opacity="0.50"/>
        <rect x="1020" y="-35" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="1032" y="-30" width="13" height="484" fill="url(#ray)" fill-opacity="0.68"/>
        </g>
        <path d="M -40 902.5 L -8 899.3 L 24 895.4 L 56 890.6 L 88 884.6 L 120 877.1 L 152 867.9 L 184 857.0 L 216 844.3 L 248 829.7 L 280 813.3 L 312 795.1 L 344 775.3 L 376 754.2 L 408 731.8 L 440 708.6 L 472 684.9 L 504 660.9 L 536 636.9 L 568 613.4 L 600 590.6 L 632 568.8 L 664 548.2 L 696 529.2 L 728 511.8 L 760 496.2 L 792 482.5 L 824 470.7 L 856 460.6 L 888 452.3 L 920 445.5 L 952 440.0 L 984 435.7 L 1016 432.2 L 1048 429.1" fill="none" stroke="#7DFFC8" stroke-width="26" stroke-opacity="0.8" filter="url(#soft)"/>
        <circle cx="199" cy="320" r="3.4" fill="#FFFFFF" fill-opacity="0.36"/>
        <circle cx="215" cy="526" r="2.3" fill="#FFFFFF" fill-opacity="0.39"/>
        <circle cx="401" cy="325" r="3.5" fill="#FFFFFF" fill-opacity="0.44"/>
        <circle cx="206" cy="458" r="3.5" fill="#FFFFFF" fill-opacity="0.52"/>
        <circle cx="918" cy="178" r="3.3" fill="#FFFFFF" fill-opacity="0.51"/>
        <circle cx="388" cy="364" r="2.7" fill="#FFFFFF" fill-opacity="0.61"/>
        <circle cx="822" cy="142" r="3.1" fill="#FFFFFF" fill-opacity="0.44"/>
        <circle cx="160" cy="510" r="3.1" fill="#FFFFFF" fill-opacity="0.40"/>
        <circle cx="658" cy="177" r="4.0" fill="#FFFFFF" fill-opacity="0.42"/>
        <circle cx="118" cy="176" r="2.9" fill="#FFFFFF" fill-opacity="0.50"/>
        <circle cx="376" cy="88" r="2.5" fill="#FFFFFF" fill-opacity="0.68"/>
        <circle cx="478" cy="412" r="2.3" fill="#FFFFFF" fill-opacity="0.36"/>
        <circle cx="351" cy="232" r="2.4" fill="#FFFFFF" fill-opacity="0.41"/>
        <circle cx="111" cy="483" r="3.1" fill="#FFFFFF" fill-opacity="0.39"/>
        <circle cx="714" cy="174" r="2.3" fill="#FFFFFF" fill-opacity="0.55"/>
        <circle cx="846" cy="93" r="3.8" fill="#FFFFFF" fill-opacity="0.41"/>
        <path d="M 342.77 267.73 L 570.77 461.73 A 66.0 66.0 0 0 1 570.77 562.27 L 342.77 756.27 A 66.0 66.0 0 0 1 257.23 655.73 L 426.15 512.00 L 257.23 368.27 A 66.0 66.0 0 0 1 342.77 267.73 Z" fill="url(#glass)"/>
        <rect x="584" y="668" width="212" height="104" rx="52.0" fill="url(#amber)"/>
        </g>
        </g>
        </svg>
        """
}
