# WALRUS POWER CONVERTERS

A simple mod for converting power between the energy systems of [Kinetica](https://github.com/itsslikko/kinetica) and [Industrialtest](https://git.cubesoftware.xyz/mrkubax10/industrialtest).

## The Blocks

### Electric Motor
Based on the Kinetica creative motor, the electric motor consumes Industrialtest EU and outputs Kinetica KU at a settable RPM, consuming EU from its buffer scaling with its RPM.
The default balance should consume power equivalent to a single Industrialtest HV solar array and should output power equivalent to a Kinetica Steam Engine.
It accepts an input voltage that reads from Industrialtest.api.hvPowerFlow, so it should track any modifications made to that value.
The crafting recipe is as follows, with the cables and circuit being from Industrialtest:

| insulated copper cable | insulated copper cable      | insulated copper cable |
|------------------------|-----------------------------|------------------------|
| electronic circuit     | Kinetica mechanical bearing | Kinetica shaft         |
| insulated copper cable | insulated copper cable      | insulated copper cable |


### Rotary Generator
Originally copied from Industrialtest's `power_storage.lua`, with Kinetica KU consumption added loosely based on Kinetica's mechanical bearing, this block consumes Kinetica KU and outputs Industrialtest EU.
It has an output voltage that also reads from hvPowerFlow, though its internal power generation scales with its input RPM and has an efficiency penalty.
At 64 RPM (the equivalent of a fueled Kinetica steam engine), it consumes KU equivalent to one full steam engine, while producing EU equivalent to 95% of one HV Solar Array.
The crafting recipe is as follows, with the cables and refined iron being from Industrialtest:

| insulated copper cable | insulated copper cable      | insulated copper cable |
|------------------------|-----------------------------|------------------------|
| refined iron ingot     | Kinetica mechanical bearing | Kinetica shaft         |
| insulated copper cable | insulated copper cable      | insulated copper cable |

## Transparency

* **AI Use:** 
    * The Electric Motor was initially copied from Kinetica, which uses AI to generate initial implementations.  All differences from the Kinetica creative motor were made by hand.
    * The Rotary Generator's Kinetica consumption features were copied & pasted from an AI-generated KU consumer that was initially based on Kinetica's mechanical bearing.
    * The only new textures - the ones for the rotary generator, were modified by hand from Kinetica's creative motor textures.  Thus, the textures are all still human-made.
    * The only AI used was a locally-running, open-weight model running on open-source software.

## Roadmap/Envisioned Features for the Future

* Additional configurability (max RPMs, EU voltage, etc)
* I might add converters for other mods at some point, such as Elepower or Techage.
* Rework for modularity (If I add enough other mods)
