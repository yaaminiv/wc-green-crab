#!/bin/bash

#SBATCH --partition=medmem          								 				  								  	     		    # Queue selection
#SBATCH --job-name=yrv_entap       							 															        # Job name
#SBATCH --mail-type=ALL              							   				     									     		    # Mail events (BEGIN, END, FAIL, ALL)
#SBATCH --mail-user=yaamini.venkataraman@whoi.edu    				    									    		    # Where to send mail
#SBATCH --nodes=1                                                									            # One node
#SBATCH --exclusive                                                 								          # All 36 procs on the one node
#SBATCH --mem=500gb                                                  								          # Job memory request
#SBATCH --qos=unlim            								   															     	    	# Unlimited time allowed
#SBATCH --time=7-00:00:00           								   															     	    	# Time limit (d-hh:mm:ss)
#SBATCH --output=yrv_entap%j.log  								   															     		# Standard output/error
#SBATCH --chdir=/scratch/yaamini.venkataraman/wc-green-crab/output/06e-entap	  # Working directory for this script

#Adapted from the following:
#script by Zac Tobias: https://github.com/tepoltlab/RhithroLoxo_DE/blob/master/Snakefile

#Exit script if any command fails
set -e

#Load modules
module load entap
module load interproscan

#Program directory
ENTAP=/apps/EnTAP/2.3.0/

#Directory and file paths
TRINITY_DIR=/scratch/yaamini.venkataraman/wc-green-crab/output/06c-trinity
BLAST_DIR=/scratch/yaamini.venkataraman/wc-green-crab/output/06d-blast
OUTPUT_DIR=/scratch/yaamini.venkataraman/wc-green-crab/output/06e-entap
HOME_DIR=/user/yaamini.venkataraman

which python #Confirm that conda version of python is not being used

# PREPARE FOR ENTAP ANNOTATION

echo "Download external databases"

# Make EnTap database
# Several databases can be downloaded and configured within EnTAP (UniProt Trembl, Uniprot Swiss-Prot, NCBI NR, NCBI Refseq Complete). However, the UnRef 90 database must be downloaded separately
# Download UniRef90
wget ftp://ftp.uniprot.org/pub/databases/uniprot/uniref/uniref90/uniref90.fasta.gz

# EnTAP parses taxonomic information from reference database headers for contaminant filtering and taxonomic weighting.
# The existing uniref header format is incompatible with EnTAP. Using Zac's script to reformat the headers so they can be parsed by EnTAP
gunzip -c uniref90.fasta.gz > uniref90.fasta
python ${HOME_DIR}/06e-reformat_uniref.py uniref90.fasta uniref90_rf.fasta
gzip uniref90_rf.fasta
rm uniref90.fasta

echo "External database download complete"

echo "Start EnTAP configuration"

# Configure EnTAP to index the reference databases into diamond format
${ENTAP}/bin/EnTAP --config \
--run-ini ${OUTPUT_DIR}/entap_run.params \
--entap-ini ${ENTAP}/entap_config.ini \
-t 35

echo "EnTAP configuration complete"

# RUN ENTAP ANNOTATION

echo "Start EnTAP annotation"

#Run EnTAP. The goal is to identify contaminated sequences to remove from the transcriptome.

${ENTAP}/bin/EnTAP --run \
--run-ini ${OUTPUT_DIR}/entap_run.params \
--entap-ini ${ENTAP}/entap_config.ini \
-t 35

echo "EnTAP annotation complete"

# REMOVE CONTAMINATED SEQUENCES

echo "Remove contaminated sequences"

# Remove contaminated sequences from the transcriptome
awk 'FNR>1 {{print ">"$1}}' ${OUTPUT_DIR}/entap_outfiles/final_results/annotated_contam.tsv > ${OUTPUT_DIR}/entap_outfiles/final_results/contam_list.txt
python ${HOME_DIR}/06d-fasta_subsetter.py ${OUTPUT_DIR}/entap_outfiles/transcriptomes/filtered_transcripts_min_exp_1_final.fasta ${OUTPUT_DIR}/contam_list.txt REMOVE
mv ${OUTPUT_DIR}/entap_outfiles/final_results/contam_lis_REMOVE.fasta ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta

echo "Contaminated sequence removal complete"

# TRANSCRIPTOME ASSEMBLY STATISTICS FOR FILTERED TRANSCRIPTOME

#Load module, activate the shell hook, and load environment
module load miniconda/25.9
eval "$(conda shell.bash hook)"
conda activate trinity_env

echo "Start transcript assembly statistic calculations"

# Create new TPM matrix for filtered transcriptome
#Parse the input files and extract matching IDs
#Only retain lines if they are in the filtered FASTA file
awk '
NR==FNR {
    if (/^>/) {
        sub(/^>/, "")
        ids[$1] = 1
    }
    next
}
FNR==1 || ($1 in ids)
' ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta \
${TRINITY_DIR}/supertranscript_output/salmon.isoform.TPM.not_cross_norm \
> ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta_salmon.TPM.not_cross_norm

# Calculate Ex50 statistics
contig_ExN50_statistic.pl ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta_salmon.TPM.not_cross_norm \
${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta \
| tee ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved_ExN50.stats

# Calculate N50 statistics
TrinityStats.pl ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved.fasta \
> ${OUTPUT_DIR}/entap_outfiles/final_results/transcriptome_entapContamRemoved_N50.txt

echo "Completed transcript assembly statistic calculations"

echo "Ready to proceed to the next analytical step"
