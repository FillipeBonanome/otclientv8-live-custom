uniform mat4 u_Color;
varying vec2 v_TexCoord;
varying vec2 v_TexCoord2;
uniform sampler2D u_Tex0;
void main()
{
    vec4 texcolor = texture2D(u_Tex0, v_TexCoord);
    if(texcolor.a < 0.01) discard;
    // flat gray silhouette (creatures not discovered yet in the bestiary)
    gl_FragColor = vec4(0.36, 0.36, 0.39, texcolor.a);
}
