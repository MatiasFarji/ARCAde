# Bouncy Castle discovers its JCA algorithms by class name and instantiates
# the registered implementations reflectively.
-keep class org.bouncycastle.jcajce.provider.** { *; }
-keep class org.bouncycastle.jce.provider.** { *; }
-keep class org.bouncycastle.pqc.jcajce.provider.** { *; }

# The desktop provider also includes optional LDAP certificate stores.
# ARCAde validates with local trust anchors and never uses those stores.
-dontwarn javax.naming.**
